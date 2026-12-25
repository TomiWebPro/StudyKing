import 'dart:async' show Completer;
import 'dart:convert';
import 'dart:io' show File;
import 'package:crypto/crypto.dart' show sha256;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/utils/classifier_choice.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/topic_title_matcher.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/lessons/services/slide_deck_generator.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';
import 'package:studyking/features/questions/services/question_validator.dart';
typedef ProcessingProgressCallback = void Function(ProcessingStatus status, String stageDescription);

/// Tally of the validating stage (#2746): how many re-read questions were
/// approved vs flagged needs-review, plus warnings for questions that
/// could not be re-read or transitioned.
class _QuestionValidationOutcome {
  final int validatedCount;
  final int needsReviewCount;

  /// Questions that passed or failed but whose status could not be saved.
  final int unsavedCount;
  final List<String> warnings;

  const _QuestionValidationOutcome({
    required this.validatedCount,
    required this.needsReviewCount,
    this.unsavedCount = 0,
    required this.warnings,
  });

  /// True only when at least one persisted question was re-read and every
  /// re-read question was rejected — unreadable questions stay pending and
  /// do not count either way.
  bool get allRejected => needsReviewCount > 0 && validatedCount == 0;
}

/// Cooperative cancellation token for a single [ContentPipeline] run (#484).
///
/// Every run owns its own token. Cancelling one run can never abort another
/// (queued or later) run, and a cancelled run can never be revived by
/// starting a new one: a token is never reset, only replaced per run.
class PipelineCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

class ContentPipeline {
  final LlmService _llmService;
  final JevDocumentService? _jev;
  final SourceRepository _sourceRepository;

  SourceRepository get sourceRepository => _sourceRepository;

  /// The slide-deck generator wired into this pipeline (#2741), exposed
  /// for provider-wiring tests; `null` only when a caller constructs the
  /// pipeline without one (the stage then records a skip marker).
  SlideDeckGenerator? get slideDeckGenerator => _slideDeckGenerator;
  final TopicRepository _topicRepository;
  final QuestionRepository _questionRepository;
  final LessonAgentService? _lessonAgentService;
  final SlideDeckGenerator? _slideDeckGenerator;
  final FlashcardGenerator? _flashcardGenerator;
  final DocumentExtractor _documentExtractor;
  final WebScraper _webScraper;
  final ChunkedContentProcessor _chunkedProcessor;
  final SubjectRepository _subjectRepository;
  final QuestionValidator _questionValidator;
  final String _localeName;
  final String _feature;
  static final Logger _logger = const Logger('ContentPipeline');

  AppLocalizations get _l10n => lookupAppLocalizations(Locale(_localeName));

  ContentPipeline({
    required LlmService llmService,
    JevDocumentService? jev,
    required SourceRepository sourceRepository,
    required TopicRepository topicRepository,
    required QuestionRepository questionRepository,
    LessonAgentService? lessonAgentService,
    SlideDeckGenerator? slideDeckGenerator,
    FlashcardGenerator? flashcardGenerator,
    DocumentExtractor? documentExtractor,
    WebScraper? webScraper,
    ChunkedContentProcessor? chunkedProcessor,
    SubjectRepository? subjectRepository,
    QuestionValidator? questionValidator,
    required String transcriptionModelId,
    required String localeName,
    AsrEngine? asrEngine,
    String feature = 'pdf_ingestion',
  })  : _llmService = llmService,
        _jev = jev,
        _sourceRepository = sourceRepository,
        _topicRepository = topicRepository,
        _questionRepository = questionRepository,
        _lessonAgentService = lessonAgentService,
        _slideDeckGenerator = slideDeckGenerator,
        _flashcardGenerator = flashcardGenerator,
        _documentExtractor =
            documentExtractor ?? DocumentExtractor(llmService: llmService, modelId: transcriptionModelId, localeName: localeName, asrEngine: asrEngine),
        _webScraper = webScraper ?? WebScraper(),
        _chunkedProcessor = chunkedProcessor ??
            ChunkedContentProcessor(
              llmService: llmService,
              jev: jev,
              localeName: localeName,
              feature: feature,
            ),
        _subjectRepository = subjectRepository ?? SubjectRepository(),
        _questionValidator = questionValidator ?? const QuestionValidator(),
        _localeName = localeName,
        _feature = feature;

  /// Token of the run currently executing, if any (#484). Used to scope
  /// cancellation to the run in flight instead of a flag shared by all runs.
  PipelineCancelToken? _activeRunToken;

  /// Token of the most recently submitted run, including one still queued
  /// behind [_activeRunToken] (#484).
  PipelineCancelToken? _latestRunToken;

  /// Source id owned by each submitted run, keyed by its cancel token
  /// (#2602). Lets a caller cancel exactly the run that owns a deleted
  /// source instead of aborting unrelated ingestion work.
  final Map<PipelineCancelToken, String> _runSourceIds =
      <PipelineCancelToken, String>{};

  /// Tail of the run queue: completes when the currently executing
  /// [processFullPipeline] run has finished. New runs chain onto it, so at
  /// most one run executes at a time (#2334).
  Future<void> _runTail = Future<void>.value();

  /// Runs [action] after every previously queued run has finished.
  ///
  /// This pipeline holds mutable per-run state - the chunked processor's
  /// cancel flag and `failedChunkCount`, and [_failedQuestionSaveCount]. Two
  /// concurrent runs (e.g. a bulk-queue job and a foreground upload sharing
  /// the singleton) would clobber each other: a second run's `reset()`
  /// zeroes the first run's counters so it can complete as success while its
  /// chunks failed (#2334). Cancellation is per-run via [PipelineCancelToken]
  /// (#484), so serialising the users removes the remaining whole class of
  /// races.
  Future<T> _serialised<T>(Future<T> Function() action) {
    final released = Completer<void>();
    final previous = _runTail;
    _runTail = released.future;
    return previous
        .then((_) => action())
        .whenComplete(released.complete);
  }

  /// Generated questions whose repository create failed during the current
  /// run (#826). Reset at the start of each question-generation stage and
  /// surfaced on the source instead of silently dropping the questions.
  int _failedQuestionSaveCount = 0;

  /// Cancels the run in flight and the most recently submitted one, if any.
  ///
  /// Callers that own a specific run should pass a [PipelineCancelToken] to
  /// [processFullPipeline] and cancel that token via [cancelRun] instead:
  /// cancelling one run must never abort an unrelated run (#484).
  void cancel() {
    final active = _activeRunToken;
    final latest = _latestRunToken;
    if (active != null) cancelRun(active);
    if (latest != null && !identical(latest, active)) cancelRun(latest);
  }

  /// Cancels exactly the run that owns [token] (#484).
  ///
  /// When [token] belongs to the run in flight, the chunked processor is
  /// signalled too so an in-progress chunk loop stops at its next chunk.
  void cancelRun(PipelineCancelToken token) {
    token.cancel();
    if (identical(_activeRunToken, token)) {
      _chunkedProcessor.cancel();
    }
  }

  /// Cancels exactly the run(s) that own [sourceId] (#2602).
  ///
  /// Used when a source is deleted: only the ingestion run that could
  /// re-save it must stop, never a run processing another source.
  void cancelForSource(String sourceId) {
    final tokens = _runSourceIds.entries
        .where((entry) => entry.value == sourceId)
        .map((entry) => entry.key)
        .toList();
    for (final token in tokens) {
      cancelRun(token);
    }
  }

  Future<Result<Source>> processUpload({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
  }) async {
    try {
      final contentHash = await _computeContentHash(content);
      final duplicatesResult =
          await _findDuplicatesByHash(contentHash, studentId);
      if (duplicatesResult.isFailure) {
        _logger.w(
          'Failed to check for duplicate content',
          duplicatesResult.error,
        );
        return Result.failure(duplicatesResult.error);
      }
      // Only a completed source blocks re-upload (#343): a failed or
      // pending attempt with the same hash is retryable, not a duplicate.
      final completedDuplicate = duplicatesResult.data!.completed;
      if (completedDuplicate != null) {
        return Result.failure(
          'DUPLICATE:${completedDuplicate.id}:${completedDuplicate.title}',
        );
      }
      final source = Source(
        id: IdGenerator.generate('src'),
        title: title,
        type: type,
        content: content,
        subjectId: subjectId,
        topicId: topicId,
        syllabusId: syllabusId,
        sourceUrl: sourceUrl,
        studentId: studentId,
        language: language,
        processingStatus: ProcessingStatus.pending.name,
        createdAt: DateTime.now(),
        contentHash: contentHash,
      );

      final createResult = await _sourceRepository.create(source);
      if (createResult.isFailure) {
        _logger.w('Failed to save source ${source.id}', createResult.error);
        return Result.failure(createResult.error);
      }
      _logger.d('Source saved: ${source.id}');
      return Result.success(source);
    } catch (e) {
      _logger.w('Failed to save source', e);
      return Result.failure(e.toString());
    }
  }

  /// Hashes the material a source actually represents (#1313).
  ///
  /// File uploads carry a `file://` URI as [content]; hashing that string
  /// only covers the path, so a changed file at the same path looked like a
  /// duplicate and a moved file looked new. Hash the file bytes instead,
  /// falling back to the URI hash when the file cannot be read (extraction
  /// will surface a readable error for that case anyway).
  Future<String> _computeContentHash(String content) async {
    if (!kIsWeb && content.startsWith('file://')) {
      final path = content.substring('file://'.length);
      try {
        final bytes = await File(path).readAsBytes();
        return sha256.convert(bytes).toString();
      } catch (e) {
        _logger.w(
          'Failed to read $path for duplicate hashing; hashing the URI instead',
          e,
        );
      }
    }
    return sha256.convert(utf8.encode(content)).toString();
  }

  /// Finds sources with the same content hash for the same student (#1313),
  /// split by processing status (#343).
  ///
  /// Only a completed source is a true duplicate: a failed or pending source
  /// with the same hash is a retryable attempt and must not permanently lock
  /// the file out. The student scope matters: every student shares one Hive
  /// box, so an unscoped match rejected student B's upload as a duplicate of
  /// student A's source and leaked A's title in the error. A failed read
  /// propagates instead of being treated as "no duplicates" (fail closed).
  Future<Result<({Source? completed, Source? retryable})>>
      _findDuplicatesByHash(String hash, String studentId) async {
    final allResult = await _sourceRepository.getAll();
    if (allResult.isFailure) {
      return Result.failure(allResult.error ?? 'Failed to load sources');
    }
    Source? completed;
    Source? retryable;
    for (final s in allResult.data ?? <Source>[]) {
      if (s.contentHash != hash) continue;
      if (s.studentId != studentId) continue;
      if (s.processingStatus == ProcessingStatus.completed.name) {
        completed ??= s;
      } else {
        retryable ??= s;
      }
    }
    return Result.success((completed: completed, retryable: retryable));
  }

  /// Classifies a raw failure before localization (#1099). The returned
  /// kind is stamped on the [Result] so retry logic downstream keys on the
  /// structured kind, never on the localized display string.
  ResultErrorKind errorKindFor(dynamic error) => classifyResultError(error);

  String userFriendlyError(dynamic error) =>
      userFriendlyErrorMessage(error, _l10n);

  /// Like [userFriendlyError], but returns null when the error has no
  /// known user-facing mapping (#1991), so the caller can show its own
  /// generic message instead of echoing raw internal ids or exception text.
  String? userFriendlyErrorOrNull(dynamic error) {
    final msg = error.toString();
    // Duplicate uploads keep their specific, localized message.
    if (msg.startsWith('DUPLICATE:')) {
      return userFriendlyErrorMessage(error, _l10n);
    }
    final kind = classifyResultError(error);
    if (kind == ResultErrorKind.network || kind == ResultErrorKind.unknown) {
      return null;
    }
    return userFriendlyErrorMessage(error, _l10n);
  }

  /// Maps a raw pipeline error to a student-readable, localized message.
  ///
  /// Static so UI that holds only a raw job error (e.g. the bulk job tile)
  /// can translate it without constructing a pipeline. Raw internal codes
  /// such as `DUPLICATE:<sourceId>:<title>` never reach the student.
  static String userFriendlyErrorMessage(
      dynamic error, AppLocalizations l10n) {
    final msg = error.toString();
    // Duplicate uploads are reported internally as
    // `DUPLICATE:<sourceId>:<title>` (#944); never surface the raw code
    // or source id to the user. The title itself may contain colons, so
    // only the first two separators are structural.
    if (msg.startsWith('DUPLICATE:')) {
      final parts = msg.split(':');
      final duplicateTitle =
          parts.length > 2 ? parts.sublist(2).join(':').trim() : '';
      return duplicateTitle.isEmpty
          ? l10n.pipelineErrorDuplicate
          : l10n.pipelineErrorDuplicateTitle(duplicateTitle);
    }
    switch (classifyResultError(error)) {
      case ResultErrorKind.timeout:
        return l10n.pipelineErrorTimeout;
      case ResultErrorKind.rateLimited:
        return l10n.pipelineErrorRateLimited;
      case ResultErrorKind.auth:
        return l10n.pipelineErrorInvalidApiKey;
      case ResultErrorKind.modelNotFound:
        return l10n.pipelineErrorModelNotFound;
      case ResultErrorKind.malformedResponse:
        return l10n.pipelineErrorMalformedResponse;
      case ResultErrorKind.unreadableFile:
        return l10n.pipelineErrorUnreadableFile;
      case ResultErrorKind.encryptedFile:
        return l10n.pipelineErrorEncryptedFile;
      case ResultErrorKind.noTextFound:
        return l10n.pipelineErrorNoTextFound;
      // An oversized provider body is unusable input, like a malformed one;
      // the raw technical detail stays in the logs.
      case ResultErrorKind.responseTooLarge:
        return l10n.pipelineErrorMalformedResponse;
      case ResultErrorKind.network:
      case ResultErrorKind.unknown:
        return msg;
    }
  }

  /// Processes [content] through the full ingestion pipeline.
  ///
  /// Runs are serialised onto this shared instance (#2334): the second
  /// caller waits until the first run finishes, so failure counters can
  /// never leak between runs. Pass a [PipelineCancelToken] via [cancelToken]
  /// to cancel exactly this run (#484).
  Future<Result<Source>> processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    // #1095: default true so production paths that omit the flag (bulk
    // ingestion, reprocess screens) actually run the slide-deck stage
    // now that contentPipelineProvider supplies a generator.
    bool generateSlideDecks = true,
    bool generateFlashcards = false,
    // Syllabus intent carried separately from [type] (#2605): media inputs
    // keep their real type so OCR/ASR runs, while topic extraction still
    // treats the extracted text as a syllabus.
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = _defaultAllowedTypes,
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    // #3335: reprocessing a source that already has extracted text must
    // not run that text through media extraction again (an image would be
    // OCR'd on its own OCR output). When non-null the text is used as the
    // extraction result and the stored content/contentHash are kept.
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
  }) {
    final runToken = cancelToken ?? PipelineCancelToken();
    _latestRunToken = runToken;
    return _serialised(() {
      _activeRunToken = runToken;
      return _processFullPipeline(
        title: title,
        content: content,
        type: type,
        studentId: studentId,
        classificationModelId: classificationModelId,
        summarizationModelId: summarizationModelId,
        generationModelId: generationModelId,
        subjectId: subjectId,
        topicId: topicId,
        syllabusId: syllabusId,
        sourceUrl: sourceUrl,
        language: language,
        possibleTopics: possibleTopics,
        generateQuestions: generateQuestions,
        generateLessons: generateLessons,
        generateSlideDecks: generateSlideDecks,
        generateFlashcards: generateFlashcards,
        syllabusMode: syllabusMode,
        validator: validator,
        allowedQuestionTypes: allowedQuestionTypes,
        onProgress: onProgress,
        existingSourceId: existingSourceId,
        oldQuestionIds: oldQuestionIds,
        reuseExtractedText: reuseExtractedText,
        runToken: runToken,
      ).whenComplete(() {
        if (identical(_activeRunToken, runToken)) _activeRunToken = null;
        if (identical(_latestRunToken, runToken)) _latestRunToken = null;
        _runSourceIds.remove(runToken);
      });
    });
  }

  Future<Result<Source>> _processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = _defaultAllowedTypes,
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    String? reuseExtractedText,
    required PipelineCancelToken runToken,
  }) async {
    if (runToken.isCancelled) {
      // A cancel issued while this run was queued: never create a source
      // for work the student already cancelled (#484).
      _logger.d('Pipeline run cancelled before starting');
      return Result.failure(_l10n.pipelineErrorCancelled);
    }
    var sourceId = existingSourceId ?? IdGenerator.generate('src');
    // Register the source this run owns before any await (#2602): a delete
    // arriving mid-run must find and cancel exactly this token.
    _runSourceIds[runToken] = sourceId;
    Source source;
    try {
      final contentHash = await _computeContentHash(content);
      if (existingSourceId == null) {
        final duplicatesResult =
            await _findDuplicatesByHash(contentHash, studentId);
        if (duplicatesResult.isFailure) {
          _logger.w(
            'Failed to check for duplicate content',
            duplicatesResult.error,
          );
          return Result.failure(duplicatesResult.error);
        }
        final duplicates = duplicatesResult.data!;
        // Only a completed source blocks re-ingestion. A failed/pending
        // source with the same hash is reused so a bulk retry (which
        // carries no existingSourceId) updates the same record instead of
        // being rejected as DUPLICATE (#343).
        final completedDuplicate = duplicates.completed;
        if (completedDuplicate != null && completedDuplicate.id != sourceId) {
          return Result.failure(
            'DUPLICATE:${completedDuplicate.id}:${completedDuplicate.title}',
          );
        }
        final retryable = duplicates.retryable;
        if (retryable != null) {
          _logger.i(
            'Reusing failed/pending source ${retryable.id} for retry '
            'instead of creating a duplicate record',
          );
          sourceId = retryable.id;
          // The run now owns the reused source id, not the generated one.
          _runSourceIds[runToken] = sourceId;
        }
      }
      // #1898: a reprocess must start from the stored source so topic /
      // syllabus links, createdAt and already-generated artefacts survive
      // unless this run regenerates them. Building a fresh Source here
      // wiped all of those when save() replaced the stored row.
      Source? existingSource;
      if (existingSourceId != null) {
        final existingResult = await _sourceRepository.get(existingSourceId);
        if (existingResult.isFailure) {
          _logger.w(
            'Failed to load existing source $existingSourceId for '
            'reprocess; falling back to the refreshed fields only',
            existingResult.error,
          );
        } else {
          existingSource = existingResult.data;
        }
      }
      source = existingSource != null
          ? existingSource.copyWith(
              title: title,
              type: type,
              // #3335: a reuse run carries the already-extracted text as its
              // payload; keep the stored content (the original file
              // reference) and its hash instead of overwriting them with
              // the text.
              content: reuseExtractedText != null
                  ? existingSource.content
                  : content,
              subjectId:
                  subjectId.isNotEmpty ? subjectId : existingSource.subjectId,
              topicId: topicId.isNotEmpty ? topicId : existingSource.topicId,
              syllabusId: syllabusId.isNotEmpty
                  ? syllabusId
                  : existingSource.syllabusId,
              sourceUrl: sourceUrl,
              studentId:
                  studentId.isNotEmpty ? studentId : existingSource.studentId,
              language:
                  language.isNotEmpty ? language : existingSource.language,
              processingStatus: ProcessingStatus.pending.name,
              contentHash: reuseExtractedText != null
                  ? existingSource.contentHash
                  : contentHash,
              errorMessage: '',
            )
          : Source(
              id: sourceId,
              title: title,
              type: type,
              content: content,
              subjectId: subjectId,
              topicId: topicId,
              topicIds: topicId.isNotEmpty ? [topicId] : const [],
              syllabusId: syllabusId,
              sourceUrl: sourceUrl,
              studentId: studentId,
              language: language,
              processingStatus: ProcessingStatus.pending.name,
              createdAt: DateTime.now(),
              contentHash: contentHash,
            );
      final persistResult = existingSourceId != null
          ? await _sourceRepository.save(sourceId, source)
          : await _sourceRepository.create(source);
      if (persistResult.isFailure) {
        _logger.w(
          'Failed to persist source ${source.id}',
          persistResult.error,
        );
        return Result.failure(persistResult.error);
      }
      _logger.d('Source created: ${source.id}');
    } catch (e) {
      _logger.w('Failed to create initial source', e);
      return Result.failure(e.toString());
    }

    // Tracks staged progress across the pipeline so the failure handler
    // below can persist what was already extracted instead of rewriting
    // the pristine `source` and wiping staged artefacts (#339).
    Source updated = source;

    try {
      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      onProgress?.call(ProcessingStatus.extracting, _l10n.pipelineStageExtracting);
      updated = _updateStatus(updated, ProcessingStatus.extracting);
      final ExtractionResult extractionResult;
      if (reuseExtractedText != null) {
        // #3335: the stored text is already validated material - reuse it as
        // plain text instead of re-running media extraction (OCR/ASR) on it.
        // The media type stays untouched; only the extraction step is skipped.
        _logger.d(
          'Reusing stored extracted text for source ${source.id} '
          '(${reuseExtractedText.length} chars); extraction skipped',
        );
        extractionResult = ExtractionResult(
          text: reuseExtractedText,
          extractionMethod: updated.extractionMethod,
        );
      } else {
        final extractionOutcome = await _documentExtractor.extractText(
          rawContent: content,
          sourceType: type,
          sourceUrl: sourceUrl,
        );
        if (extractionOutcome.isFailure || extractionOutcome.data == null) {
          final userMsg = userFriendlyError(
              extractionOutcome.error ?? 'Extraction failed');
          _logger.w(
            'Extraction failed for source ${source.id}: ${extractionOutcome.error}',
          );
          final failed = updated.copyWith(
            processingStatus: ProcessingStatus.failed.name,
            errorMessage: userMsg,
          );
          final failedSave = await _saveSource(failed);
          if (failedSave.isFailure) {
            _logger.w(
              'Failed to persist failed source ${source.id}',
              failedSave.error,
            );
          }
          return Result.failure(
            userMsg,
            errorKind: extractionOutcome.errorKind ??
                errorKindFor(extractionOutcome.error ?? 'Extraction failed'),
          );
        }
        extractionResult = extractionOutcome.data!;
      }

      // A cancel issued while extraction was awaited wins over whatever
      // extraction returned: the source must end terminal with a cancel
      // message, not stuck or mislabelled (#380, #1312).
      if (runToken.isCancelled) return await _cancelledRunResult(updated);

      // Vision integrity (agent_must_read.md §9, Vision Next-Term §3.1): never
      // persist a raw URL/path as `extractedText`. When extraction could not
      // recover real material (e.g. transcript missing, OCR unavailable for an
      // image/audio/video URL), the ExtractionResult is an error. Halt the
      // pipeline there and surface a student-readable failure instead of letting
      // the classification/summarisation/question stages run on a URL string as
      // if it were the student's material.
      if (extractionResult.isError) {
        final failed = updated.copyWith(
          processingStatus: ProcessingStatus.failed.name,
          extractionMethod: extractionResult.extractionMethod,
          // #3335: a failed extraction must never erase readable material a
          // previous run already stored (reprocessing an image used to wipe
          // its OCR text here). Fresh sources have '' anyway.
          extractedText: updated.extractedText,
          chunks: updated.chunks,
          // #1898: a failed reprocess must not wipe figures from the
          // stored source; they are only replaced when a run regenerates
          // them, as a figures-only file does (#3712, #3926).
          figuresJson: extractionResult.figures.isNotEmpty
              ? extractionResult.figuresToJson()
              : updated.figuresJson,
          extractionMeta: jsonEncode(extractionResult.toMetaJson()),
          errorMessage: extractionResult.errorMessage ?? 'Extraction failed',
        );
        final failedSave = await _saveSource(failed);
        if (failedSave.isFailure) {
          _logger.w(
            'Failed to persist failed source ${source.id}',
            failedSave.error,
          );
        }
        _logger.w(
          'Extraction failed for source ${source.id}: '
          '${extractionResult.errorMessage}',
        );
        final rawExtractionError =
            extractionResult.errorMessage ?? 'Extraction failed';
        return Result.failure(
          userFriendlyError(rawExtractionError),
          errorKind:
              extractionResult.errorKind ?? errorKindFor(rawExtractionError),
        );
      }

      final textToClassify = extractionResult.text.isNotEmpty
          ? extractionResult.text
          : content;

      // Resolve the effective chunks before the first save so the persisted
      // chunk index always matches the chunks actually processed below
      // (#827): oversized extraction chunks are re-split, and extraction
      // paths that carry no chunks (pasted/HTML/OCR text) get chunks derived
      // from the text instead of persisting an empty index.
      final chunks =
          extractionResult.chunks.isNotEmpty &&
                  extractionResult.chunks.every(
                    (c) =>
                        c.text.length <=
                        ChunkedContentProcessor.maxCharsPerChunk,
                  )
              ? extractionResult.chunks
              // An oversized extraction chunk would become one giant prompt
              // (and bypass the per-chunk ceiling), so re-split it instead of
              // trusting it.
              : _chunkedProcessor.splitIntoChunks(textToClassify);

      // #2742: surface truncation on the persisted source so the student
      // can see material was cut off (rendered by SourceDetailScreen for
      // non-failed sources), instead of silently completing.
      final truncationNote = extractionResult.truncated
          ? (extractionResult.truncationNote ??
              'Content was truncated during extraction; some material may be missing.')
          : null;
      if (truncationNote != null) {
        _logger.w(
          'Extracted content truncated for source ${source.id}: $truncationNote',
        );
      }

      updated = updated.copyWith(
        extractedText: extractionResult.text,
        extractionMethod: extractionResult.extractionMethod,
        errorMessage: truncationNote != null
            ? (updated.errorMessage.isEmpty
                ? truncationNote
                : '${updated.errorMessage} $truncationNote')
            : updated.errorMessage,
        chunks: _chunksToJson(chunks),
        // #1898: keep stored figures when this extraction found none;
        // only replace them when the run actually regenerates figures.
        figuresJson: extractionResult.figures.isNotEmpty
            ? extractionResult.figuresToJson()
            : updated.figuresJson,
        // #3335: a reuse run did not extract anything, so keep the stored
        // extraction metadata (page counts, confidences) instead of
        // replacing it with an empty reuse record.
        extractionMeta: reuseExtractedText != null
            ? updated.extractionMeta
            : jsonEncode(extractionResult.toMetaJson()),
      );
      final extractionSave = await _saveSource(updated);
      if (extractionSave.isFailure) {
        return Result.failure(extractionSave.error);
      }
      _logger.d('Stage 1 complete: text extracted (${extractionResult.text.length} chars) via ${extractionResult.extractionMethod}');

      _chunkedProcessor.reset();
      var studyChunks = chunks;
      // #3946: topics proposed from the content when the subject has none;
      // #3982: tracks a requested syllabus extraction that could not run.
      var effectiveTopics = possibleTopics;
      var suggestedTopics = const <String>[];

      // Subject auto-detect: when the source has no subject yet, infer it
      // from the content so topic auto-creation has a parent subject and
      // downstream question/lesson generation is correctly scoped. The
      // classifier picks a candidate key from a structured choice list; no
      // prose is scraped for a subject name.
      var effectiveSubjectId = updated.subjectId;
      if (effectiveSubjectId.isEmpty) {
        final detected = await _autoDetectSubjectId(
          textToClassify,
          classificationModelId,
        );
        if (detected.isNotEmpty) {
          effectiveSubjectId = detected;
          updated = updated.copyWith(subjectId: effectiveSubjectId);
          final subjectSave = await _saveSource(updated);
          if (subjectSave.isFailure) {
            return Result.failure(subjectSave.error);
          }
          _logger.d(
            'Stage 2 pre-step: subject auto-detected as $effectiveSubjectId',
          );
        }
      }

      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      final wantsSyllabusExtraction =
          type == SourceType.syllabus || syllabusMode;
      // #3982: a syllabus-marked upload without a subject can never reach the
      // syllabus extraction branch (it requires a subject), so record the
      // skip on the source instead of finishing silently.
      if (wantsSyllabusExtraction && effectiveSubjectId.isEmpty) {
        _logger.w(
          'Syllabus topic extraction requested for source ${updated.id} '
          'without a subject; recording skip',
        );
        final recorded = await _recordStageProblem(
          updated,
          'syllabusTopicExtractionSkipped',
          true,
          _l10n.pipelineErrorSyllabusTopicExtractionSkipped,
        );
        if (recorded.isFailure) return Result.failure(recorded.error);
        updated = recorded.data!;
      }
      // Syllabus extraction takes precedence over classification (#935):
      // UploadScreen may pass the subject's existing topic titles, which
      // would otherwise make the syllabus branch unreachable.
      final isSyllabusExtraction =
          effectiveSubjectId.isNotEmpty && wantsSyllabusExtraction;
      // #3946: with a subject but no stored topics, classification never ran
      // and every generated question persisted unlinked. Propose topics from
      // the first study chunks and classify against them instead.
      if (!isSyllabusExtraction &&
          effectiveTopics.isEmpty &&
          effectiveSubjectId.isNotEmpty) {
        onProgress?.call(ProcessingStatus.classifying, _l10n.pipelineStageClassifyingTopic);
        final suggestionContent = chunks
            .take(3)
            .map((c) => c.text)
            .join('\n\n');
        final suggestion = await _suggestTopicsFromContent(
          suggestionContent,
          classificationModelId,
        );
        if (runToken.isCancelled) return await _cancelledRunResult(updated);
        final proposed = suggestion.data ?? const <String>[];
        if (suggestion.isFailure || proposed.isEmpty) {
          _logger.w(
            'Topic suggestion for source ${updated.id} produced no usable '
            'topics: ${suggestion.error ?? 'empty topic list'}',
          );
          final recorded = await _recordStageProblem(
            updated,
            'topicSuggestionFailed',
            suggestion.error ?? true,
            _l10n.pipelineErrorTopicSuggestionFailed,
          );
          if (recorded.isFailure) return Result.failure(recorded.error);
          updated = recorded.data!;
        } else {
          suggestedTopics = proposed;
          effectiveTopics = proposed;
          _logger.d(
            'Topic suggestion for source ${updated.id}: '
            '${proposed.join(', ')}',
          );
        }
      }
      if (effectiveTopics.isNotEmpty && !isSyllabusExtraction) {
        onProgress?.call(ProcessingStatus.classifying, _l10n.pipelineStageClassifyingTopic);
        updated = _updateStatus(updated, ProcessingStatus.classifying);

        // The processor canonicalizes each classifier answer before voting
        // and reports one confidence meaning plus the classifier provenance,
        // so the stored topicConfidence is comparable whether Jev, the LLM or
        // both answered (#3304). Multi-chunk sources additionally keep every
        // topic with chunk support instead of winner-takes-all.
        List<String> matchedTopicIds = const [];
        var matchedTopicConfidence = '';
        var matchedClassifier = '';
        if (chunks.length > 1) {
          final multi = await _chunkedProcessor.classifyChunksMulti(
            chunks: chunks,
            possibleTopics: effectiveTopics,
            modelId: classificationModelId,
            subjectId: effectiveSubjectId,
          );
          if (runToken.isCancelled) return await _cancelledRunResult(updated);
          studyChunks = multi.studyChunks ?? studyChunks;
          matchedTopicIds = await resolveClassifiedTopics(
            topicNames: multi.topicNames,
            possibleTopics: effectiveTopics,
            subjectId: effectiveSubjectId,
          );
          final primary = multi.topicNames.isNotEmpty
              ? multi.topicNames.first
              : '';
          final conf = multi.confidences[primary];
          matchedTopicConfidence = conf != null
              ? conf.toStringAsFixed(2)
              : '';
          matchedClassifier = multi.classifier;
          _logger.d(
            'Chunked multi-classification: topics="${multi.topicNames.join(', ')}" '
            'primary="$primary" confidence=$matchedTopicConfidence',
          );
          // Back-compat fallback: if the multi path yields nothing (e.g. no
          // chunk votes), fall back to the single winner so legacy single-topic
          // callers still link the best guess instead of nothing.
          if (matchedTopicIds.isEmpty) {
            final single = await _chunkedProcessor.classifyChunks(
              chunks: chunks,
              possibleTopics: effectiveTopics,
              modelId: classificationModelId,
              subjectId: effectiveSubjectId,
            );
            if (runToken.isCancelled) {
              return await _cancelledRunResult(updated);
            }
            studyChunks = single.studyChunks ?? studyChunks;
            final fallbackId = await _resolveClassifiedTopic(
              single.topicId,
              effectiveTopics,
              effectiveSubjectId,
            );
            if (fallbackId.isNotEmpty) {
              matchedTopicIds = [fallbackId];
              matchedTopicConfidence = single.confidence.toStringAsFixed(2);
              matchedClassifier = single.classifier;
            }
          }
        } else {
          final classificationResult = await _chunkedProcessor.classifyChunks(
            chunks: chunks,
            possibleTopics: effectiveTopics,
            modelId: classificationModelId,
            subjectId: effectiveSubjectId,
          );
          if (runToken.isCancelled) return await _cancelledRunResult(updated);
          studyChunks = classificationResult.studyChunks ?? chunks;
          final matchedTopicId = await _resolveClassifiedTopic(
            classificationResult.topicId,
            effectiveTopics,
            effectiveSubjectId,
          );
          if (matchedTopicId.isNotEmpty) {
            matchedTopicIds = [matchedTopicId];
            matchedTopicConfidence =
                classificationResult.confidence.toStringAsFixed(2);
            matchedClassifier = classificationResult.classifier;
          }
        }
        // #3946: the classifier may decline to pick a proposed topic; the
        // first proposal is still the model's own answer for this content,
        // so link it instead of finishing unlinked.
        if (matchedTopicIds.isEmpty && suggestedTopics.isNotEmpty) {
          final matchedTopicId = await _findOrCreateTopicId(
            suggestedTopics.first,
            effectiveSubjectId,
            'Auto-created from content topic suggestion',
          );
            if (matchedTopicId.isNotEmpty) {
            matchedTopicIds = [matchedTopicId];
            _logger.d(
              'Classifier chose no topic; linked first suggested topic '
              '"${suggestedTopics.first}"',
            );
          }
        }
        if (matchedTopicIds.isNotEmpty) {
          updated = updated.copyWith(
            topicId: matchedTopicIds.first,
            topicIds: matchedTopicIds,
            topicConfidence: matchedTopicConfidence,
            topicClassifier: matchedClassifier,
          );
          final topicSave = await _saveSource(updated);
          if (topicSave.isFailure) {
            return Result.failure(topicSave.error);
          }
        }
        _logger.d(
          'Classification: topics=${matchedTopicIds.length} primary="${matchedTopicIds.isNotEmpty ? matchedTopicIds.first : ''}" confidence=$matchedTopicConfidence classifier=$matchedClassifier',
        );
        _logger.d('Stage 2 complete: ${matchedTopicIds.length} topic(s) classified');
      } else if (isSyllabusExtraction) {
        onProgress?.call(ProcessingStatus.classifying, _l10n.pipelineStageExtractingSyllabusTopics);
        updated = _updateStatus(updated, ProcessingStatus.classifying);
        final topicsResult = await _extractTopicsFromSyllabus(
          textToClassify,
          effectiveSubjectId,
          classificationModelId,
        );
        if (topicsResult.isFailure) {
          // #2234: a failed/unparsable topic list must be visible, and no
          // guessed names may be persisted - record the stage problem on the
          // source instead of silently continuing with zero topics.
          _logger.w(
            'Syllabus topic extraction failed for source ${updated.id}: '
            '${topicsResult.error}',
          );
          final recorded = await _recordStageProblem(
            updated,
            'syllabusTopicExtractionFailed',
            topicsResult.error ?? true,
            _l10n.pipelineErrorSyllabusTopicExtractionFailed,
          );
          if (recorded.isFailure) {
            return Result.failure(recorded.error);
          }
          updated = recorded.data!;
        } else if (topicsResult.data!.isNotEmpty) {
          final extractedTopicIds = topicsResult.data!;
          updated = updated.copyWith(
            topicId: extractedTopicIds.first,
            topicIds: extractedTopicIds,
            syllabusTopicIds: extractedTopicIds,
          );
          final syllabusSave = await _saveSource(updated);
          if (syllabusSave.isFailure) {
            return Result.failure(syllabusSave.error);
          }
          _logger.d('Stage 2 alternative: ${extractedTopicIds.length} topics extracted from syllabus');
        }
      }

      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      onProgress?.call(ProcessingStatus.summarizing, _l10n.pipelineStageSummarizing);
      updated = _updateStatus(updated, ProcessingStatus.summarizing);

      if (_jev != null && effectiveTopics.isEmpty && chunks.length > 1) {
        final screened = await _chunkedProcessor.classifyChunks(
          chunks: chunks,
          possibleTopics: const [],
          modelId: classificationModelId,
          subjectId: effectiveSubjectId,
        );
        if (runToken.isCancelled) return await _cancelledRunResult(updated);
        studyChunks = screened.studyChunks ?? chunks;
      }

      String summary = '';
      if (chunks.length > 1) {
        final summaryResult = await _chunkedProcessor.generateConsolidatedSummary(
          chunks: studyChunks,
          modelId: summarizationModelId,
        );
        if (summaryResult.isFailure) {
          _logger.w('Failed to generate consolidated summary: ${summaryResult.error}');
        } else {
          summary = summaryResult.data ?? '';
        }
      } else {
        summary = await _generateSummary(textToClassify, summarizationModelId);
      }

      if (summary.isNotEmpty) {
        updated = updated.copyWith(summary: summary);
        final summarySave = await _saveSource(updated);
        if (summarySave.isFailure) {
          return Result.failure(summarySave.error);
        }
      }
      _logger.d('Stage 3 complete: summary generated');

      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      if (generateQuestions) {
        onProgress?.call(ProcessingStatus.generatingQuestions, _l10n.pipelineStageGeneratingQuestions);
        updated = _updateStatus(updated, ProcessingStatus.generatingQuestions);
        _failedQuestionSaveCount = 0;

        List<String> questionIds;
        if (chunks.length > 1) {
          questionIds = await _generateQuestionsChunked(
            chunks: studyChunks,
            // The subject the source was actually filed under: the
            // auto-detected one when no subject was preselected. Question
            // generation must be scoped like the topic/syllabus stages, or
            // the questions vanish from subject-filtered views.
            subjectId: effectiveSubjectId,
            topicId: updated.topicId,
            sourceId: sourceId,
            studentId: studentId,
            generationModelId: generationModelId,
            validator: validator,
            allowedTypes: allowedQuestionTypes,
          );
        } else {
          questionIds = await _generateQuestions(
            textToClassify,
            effectiveSubjectId,
            updated.topicId,
            sourceId,
            studentId,
            generationModelId,
            validator: validator,
            allowedTypes: allowedQuestionTypes,
          );
        }

        // Surface failed question persists (#826): a discarded create
        // Result must never let the source complete as if every generated
        // question reached the bank.
        final failedQuestionSaves = _failedQuestionSaveCount;
        if (failedQuestionSaves > 0) {
          _logger.w(
            '$failedQuestionSaves generated question(s) failed to persist '
            'for source $sourceId',
          );
          if (questionIds.isEmpty && oldQuestionIds.isEmpty) {
            final failureMessage =
                'All generated questions failed to persist '
                '($failedQuestionSaves) for source $sourceId.';
            final failed = _withExtractionMeta(
              updated.copyWith(
                errorMessage: failureMessage,
                processingStatus: ProcessingStatus.failed.name,
              ),
              'failedQuestionSaveCount',
              failedQuestionSaves,
            );
            final failedSave = await _saveSource(failed);
            if (failedSave.isFailure) {
              return Result.failure(failedSave.error);
            }
            return Result.failure(failureMessage);
          }
          updated = _withExtractionMeta(
            updated.copyWith(
              errorMessage:
                  '$failedQuestionSaves generated question(s) failed to persist; '
                  'partial results generated.',
            ),
            'failedQuestionSaveCount',
            failedQuestionSaves,
          );
        }

        if (questionIds.isNotEmpty) {
          updated = updated.copyWith(
            generatedQuestionIds: questionIds,
          );
          final questionsSave = await _saveSource(updated);
          if (questionsSave.isFailure) {
            return Result.failure(questionsSave.error);
          }
          // Two-phase replacement (#338): the new bank is generated and
          // persisted BEFORE any stale question is removed, so a failed
          // regeneration can never empty the bank. Only delete stale ids
          // that were actually superseded by the new bank.
          for (final oldId in oldQuestionIds) {
            if (questionIds.contains(oldId)) continue;
            final deleteResult = await _questionRepository.delete(oldId);
            if (deleteResult.isFailure) {
              _logger.w(
                'Failed to delete stale question $oldId',
                deleteResult.error,
              );
              return Result.failure(deleteResult.error);
            }
          }
        } else if (oldQuestionIds.isNotEmpty) {
          // Regeneration produced nothing: keep the existing bank linked,
          // record the failure, and do not mark the source completed (#338).
          final bankKeptMessage = 'Question regeneration produced no '
              'questions; keeping the existing question bank.'
              '${failedQuestionSaves > 0 ? ' $failedQuestionSaves generated question(s) also failed to persist.' : ''}';
          updated = updated.copyWith(
            generatedQuestionIds: List<String>.from(oldQuestionIds),
            errorMessage: bankKeptMessage,
          );
          final bankSave = await _saveSource(updated);
          if (bankSave.isFailure) {
            return Result.failure(bankSave.error);
          }
          _logger.w(
            'Question regeneration produced no questions for source '
            '${updated.id}; keeping ${oldQuestionIds.length} existing '
            'question(s)',
          );
          final failed = updated.copyWith(
            processingStatus: ProcessingStatus.failed.name,
          );
          final failedSave = await _saveSource(failed);
          if (failedSave.isFailure) {
            return Result.failure(failedSave.error);
          }
          return Result.failure(bankKeptMessage);
        }
        _logger.d(
          'Stage 4 complete: ${questionIds.length} questions generated',
        );

        if (runToken.isCancelled) return await _cancelledRunResult(updated);
        onProgress?.call(ProcessingStatus.validating, _l10n.pipelineStageValidatingQuestions);
        updated = _updateStatus(updated, ProcessingStatus.validating);
        // #2746: the validating stage really validates — every persisted
        // question is re-read and transitioned pending -> approved /
        // needsReview. When validation rejects everything, the source
        // must not silently complete.
        final validation = await _validateGeneratedQuestions(
          updated,
          questionIds,
        );
        if (validation.warnings.isNotEmpty) {
          _logger.w('Question validation warnings: ${validation.warnings}');
        }
        if (validation.allRejected) {
          final failureMessage =
              'All ${questionIds.length} generated question(s) failed '
              'validation for source $sourceId; none were approved.';
          final failed = _withExtractionMeta(
            updated.copyWith(
              errorMessage: updated.errorMessage.isEmpty
                  ? failureMessage
                  : '${updated.errorMessage} $failureMessage',
              processingStatus: ProcessingStatus.failed.name,
            ),
            'questionValidationRejectedCount',
            validation.needsReviewCount,
          );
          final failedSave = await _saveSource(failed);
          if (failedSave.isFailure) {
            return Result.failure(failedSave.error);
          }
          return Result.failure(failureMessage);
        }
        if (validation.needsReviewCount > 0) {
          final recorded = await _recordStageProblem(
            updated,
            'questionValidationNeedsReviewCount',
            validation.needsReviewCount,
            '${validation.needsReviewCount} generated question(s) failed '
                'validation and were flagged needs-review; '
                'partial results generated.',
          );
          if (recorded.isFailure) {
            return Result.failure(recorded.error);
          }
          updated = recorded.data!;
        }
        if (validation.unsavedCount > 0) {
          final recorded = await _recordStageProblem(
            updated,
            'questionValidationUnsavedCount',
            validation.unsavedCount,
            '${validation.unsavedCount} generated question(s) could not have '
                'their validation status saved.',
          );
          if (recorded.isFailure) {
            return Result.failure(recorded.error);
          }
          updated = recorded.data!;
        }
        updated = _updateStatus(updated, ProcessingStatus.completed);

        if (updated.topicId.isEmpty && questionIds.isNotEmpty) {
          _logger.w('Questions generated with empty topicId for source ${updated.id}');
        }
      }

      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      final sourceText = updated.extractedText.isNotEmpty ? updated.extractedText : content;
      final studyText = _studyText(sourceText, chunks, studyChunks);
      // #3987: extracted figures are persisted on the source but never
      // reached a generation prompt. Every generation stage gets the compact
      // text index below; the base64 pixel bytes stay out of the prompts.
      final figures = SourceFigure.parse(updated.figuresJson);
      if (generateLessons) {
        if (_lessonAgentService != null && updated.topicId.isNotEmpty) {
          onProgress?.call(ProcessingStatus.generatingQuestions, _l10n.pipelineStageGeneratingLesson);
          // Bound the lesson prompt like the sibling generators (#939): the
          // full study text can be up to 250k chars, which overflows
          // small-context models in a single call.
          final boundedLessonText =
              studyText.length > LessonAgentService.maxSourceCharsPerLessonPrompt
                  ? studyText.substring(
                      0, LessonAgentService.maxSourceCharsPerLessonPrompt)
                  : studyText;
          if (boundedLessonText.length != studyText.length) {
            _logger.w(
              'Truncating lesson source for source ${updated.id} from '
              '${studyText.length} to ${boundedLessonText.length} chars',
            );
          }
          final lessonResult = await _lessonAgentService.generateLessonFromSource(
            subjectId: updated.subjectId.isNotEmpty ? updated.subjectId : subjectId,
            topicId: updated.topicId,
            topicTitle: title,
            // The index is appended after the bound so truncation can never
            // drop the only trace of a figure from a long source (#3987).
            sourceContent: _withFigureIndex(boundedLessonText, figures),
            localeName: _localeName,
            sourceId: sourceId,
          );
          if (lessonResult.isFailure || lessonResult.data == null) {
            // #825/#2743: a failed lesson (LLM failure, empty blocks, or a
            // failed repository create) must not be reported as a completed
            // lesson. Record a partial-failure marker on the source instead.
            const lessonFailureMessage =
                'Lesson generation failed for this source; no lesson was generated.';
            _logger.w(
              'Stage 5 failed: lesson generation failed '
              '(${lessonResult.error ?? 'no lesson returned'}) '
              'for source ${updated.id}',
            );
            final recorded = await _recordStageProblem(
              updated,
              'lessonGenerationFailed',
              true,
              lessonFailureMessage,
            );
            if (recorded.isFailure) {
              return Result.failure(recorded.error);
            }
            updated = recorded.data!;
          } else {
            // #3479: link the created lesson back to its source so it can
            // be traced, refreshed and cleaned up. The list is replaced,
            // never appended - a reprocess must not accumulate stale ids.
            updated = updated.copyWith(
              generatedLessonIds: <String>[lessonResult.data!.id],
            );
            final lessonSave = await _saveSource(updated);
            if (lessonSave.isFailure) {
              return Result.failure(lessonSave.error);
            }
            _logger.d('Stage 5 complete: lesson generated from source');
          }
        } else {
          // #1849: a requested stage that cannot run must not fall through
          // to silent success; record a skip marker + errorMessage.
          const skipMessage =
              'Lesson generation skipped for this source; no lesson was generated.';
          final reason = updated.topicId.isEmpty
              ? 'noTopic'
              : 'generatorUnavailable';
          _logger.w('Stage 5 skipped ($reason): ${updated.id}');
          onProgress?.call(
            ProcessingStatus.generatingQuestions,
            skipMessage,
          );
          final recorded = await _recordStageProblem(
            updated,
            'lessonGenerationSkipped',
            reason,
            skipMessage,
          );
          if (recorded.isFailure) {
            return Result.failure(recorded.error);
          }
          updated = recorded.data!;
        }
      }

      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      if (generateSlideDecks) {
        if (_slideDeckGenerator != null && updated.topicId.isNotEmpty) {
          onProgress?.call(ProcessingStatus.generatingQuestions, _l10n.pipelineStageGeneratingSlideDeck);
          final slideDeckResult = await _slideDeckGenerator.generateSlideDeck(
            subjectId: updated.subjectId.isNotEmpty ? updated.subjectId : subjectId,
            topicId: updated.topicId,
            topicTitle: title,
            sourceContent: _withFigureIndex(studyText, figures),
            localeName: _localeName,
          );
          if (slideDeckResult.isSuccess) {
            _logger.d('Stage 6 complete: slide deck generated from source');
          } else {
            // #1901: a failed slide deck must leave a partial-failure
            // marker on the source, not just a log line.
            const slideDeckFailureMessage =
                'Slide deck generation failed for this source; no slide deck was generated.';
            _logger.w(
              'Stage 6 failed: slide deck was not persisted: '
              '${slideDeckResult.error}',
            );
            final recorded = await _recordStageProblem(
              updated,
              'slideDeckGenerationFailed',
              true,
              slideDeckFailureMessage,
            );
            if (recorded.isFailure) {
              return Result.failure(recorded.error);
            }
            updated = recorded.data!;
          }
        } else {
          const skipMessage =
              'Slide deck generation skipped for this source; no slide deck was generated.';
          final reason = updated.topicId.isEmpty
              ? 'noTopic'
              : 'generatorUnavailable';
          _logger.w('Stage 6 skipped ($reason): ${updated.id}');
          onProgress?.call(
            ProcessingStatus.generatingQuestions,
            skipMessage,
          );
          final recorded = await _recordStageProblem(
            updated,
            'slideDeckGenerationSkipped',
            reason,
            skipMessage,
          );
          if (recorded.isFailure) {
            return Result.failure(recorded.error);
          }
          updated = recorded.data!;
        }
      }

      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      if (generateFlashcards) {
        if (_flashcardGenerator != null && updated.topicId.isNotEmpty) {
          onProgress?.call(ProcessingStatus.generatingFlashcards, _l10n.pipelineStageGeneratingFlashcards);
          updated = _updateStatus(updated, ProcessingStatus.generatingFlashcards);
          final flashcardResult = await _flashcardGenerator.generateFlashcards(
            content: _withFigureIndex(studyText, figures),
            sourceId: sourceId,
            topicId: updated.topicId,
            subjectId: updated.subjectId.isNotEmpty ? updated.subjectId : subjectId,
            modelId: generationModelId,
            localeName: _localeName,
          );
          if (flashcardResult.isSuccess) {
            final flashcardIds = flashcardResult.data!.map((f) => f.id).toList();
            updated = updated.copyWith(generatedFlashcardIds: flashcardIds);
            final flashcardsSave = await _saveSource(updated);
            if (flashcardsSave.isFailure) {
              return Result.failure(flashcardsSave.error);
            }
            // #1901: "Stage 7 complete" is logged only on success.
            _logger.d('Stage 7 complete: ${flashcardResult.data?.length ?? 0} flashcards generated from source');
          } else {
            const flashcardFailureMessage =
                'Flashcard generation failed for this source; no flashcards were generated.';
            _logger.w(
              'Stage 7 failed: flashcards were not generated: '
              '${flashcardResult.error}',
            );
            final recorded = await _recordStageProblem(
              updated,
              'flashcardGenerationFailed',
              true,
              flashcardFailureMessage,
            );
            if (recorded.isFailure) {
              return Result.failure(recorded.error);
            }
            updated = recorded.data!;
          }
        } else {
          const skipMessage =
              'Flashcard generation skipped for this source; no flashcards were generated.';
          final reason = updated.topicId.isEmpty
              ? 'noTopic'
              : 'generatorUnavailable';
          _logger.w('Stage 7 skipped ($reason): ${updated.id}');
          onProgress?.call(
            ProcessingStatus.generatingFlashcards,
            skipMessage,
          );
          final recorded = await _recordStageProblem(
            updated,
            'flashcardGenerationSkipped',
            reason,
            skipMessage,
          );
          if (recorded.isFailure) {
            return Result.failure(recorded.error);
          }
          updated = recorded.data!;
        }
      }

      // Surface chunk-level LLM failures regardless of which optional
      // stages were requested (#681). Previously this ran only inside the
      // generateQuestions branch, so with generateQuestions: false a
      // failing LLM still completed with no topic, summary or error.
      // Partial failures keep the failure count in extractionMeta and
      // complete; when nothing was produced at all, refuse to complete.
      final failedChunks = _chunkedProcessor.failedChunkCount;
      if (failedChunks > 0) {
        final currentMeta = jsonDecode(updated.extractionMeta.isNotEmpty
            ? updated.extractionMeta
            : '{}') as Map<String, dynamic>;
        currentMeta['failedChunkCount'] = failedChunks;
        final nothingProduced = updated.topicId.isEmpty &&
            updated.summary.isEmpty &&
            updated.generatedQuestionIds.isEmpty;
        if (nothingProduced) {
          final failureMessage =
              '$failedChunks chunk(s) failed during LLM processing after '
              'retries; no topic, summary or questions were generated.';
          updated = updated.copyWith(
            extractionMeta: jsonEncode(currentMeta),
            errorMessage: failureMessage,
            processingStatus: ProcessingStatus.failed.name,
          );
          final failedSave = await _saveSource(updated);
          if (failedSave.isFailure) {
            return Result.failure(failedSave.error);
          }
          _logger.w(
            'Pipeline produced no topic, summary or questions for source '
            '${updated.id}: $failedChunks chunk(s) failed after retries',
          );
          return Result.failure(failureMessage);
        }
        updated = updated.copyWith(
          extractionMeta: jsonEncode(currentMeta),
          errorMessage: '$failedChunks chunk(s) failed during LLM processing '
              'after retries; partial results generated.',
        );
        _logger.w(
          'Partial failure: $failedChunks chunk(s) failed after retries '
          'for source ${updated.id}',
        );
      }

      if (runToken.isCancelled) return await _cancelledRunResult(updated);
      onProgress?.call(ProcessingStatus.completed, _l10n.pipelineStageComplete);
      updated = _updateStatus(updated, ProcessingStatus.completed);
      final completionSave = await _saveSource(updated);
      if (completionSave.isFailure) {
        return Result.failure(completionSave.error);
      }
      _logger.d('Pipeline complete for source: ${updated.id}');

      return Result.success(updated);
    } catch (e) {
      final userMsg = userFriendlyError(e);
      _logger.w('Pipeline failed', e);
      try {
        // Persist the staged `updated` source (not the pristine `source`)
        // so extraction/summary/topic artefacts saved by earlier stages
        // survive a late failure (#339).
        final failed = updated.copyWith(
          processingStatus: ProcessingStatus.failed.name,
          errorMessage: userMsg,
        );
        final failedSave = await _saveSource(failed);
        if (failedSave.isFailure) {
          _logger.w(
            'Failed to persist failure status for source ${source.id}',
            failedSave.error,
          );
        }
        return Result.failure(userMsg, errorKind: errorKindFor(e));
      } catch (e2) {
        _logger.w('Failed to save failed source', e2);
        return Result.failure(userMsg, errorKind: errorKindFor(e));
      }
    }
  }

  Future<Result<Source>> reprocessSource(
    Source source, {
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    // #1095 keeps this off for reprocess: SlideDeckGenerator persists each
    // chapter/TOC as a NEW lesson (uuid v4) and LessonRepository has no
    // delete API, so a default-on reprocess would append a second permanent
    // deck for the same topic on every run (#1898 keeps the stored topicId).
    // Callers that really want a fresh deck must opt in explicitly.
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = _defaultAllowedTypes,
    ProcessingProgressCallback? onProgress,
    List<String>? oldQuestionIds,
  }) async {
    final hasExtractedText = source.extractedText.isNotEmpty;
    final textToProcess =
        hasExtractedText ? source.extractedText : source.content;
    if (textToProcess.isEmpty) {
      return Result.failure('Source has no content to reprocess');
    }
    final oldIds = oldQuestionIds ?? List<String>.from(source.generatedQuestionIds);
    return processFullPipeline(
      title: source.title,
      content: textToProcess,
      type: source.type,
      // #3335: reuse already-extracted text as plain text instead of
      // feeding it back through media extraction (OCR/ASR).
      reuseExtractedText: hasExtractedText ? source.extractedText : null,
      studentId: source.studentId.isNotEmpty ? source.studentId : '',
      classificationModelId: classificationModelId,
      summarizationModelId: summarizationModelId,
      generationModelId: generationModelId,
      subjectId: source.subjectId,
      // #1898: forward the stored links so a reprocess without
      // possibleTopics cannot clear the topic/syllabus.
      topicId: source.topicId,
      syllabusId: source.syllabusId,
      sourceUrl: source.sourceUrl,
      language: source.language,
      possibleTopics: possibleTopics,
      generateQuestions: generateQuestions,
      generateLessons: generateLessons,
      generateSlideDecks: generateSlideDecks,
      generateFlashcards: generateFlashcards,
      validator: validator,
      allowedQuestionTypes: allowedQuestionTypes,
      onProgress: onProgress,
      existingSourceId: source.id,
      oldQuestionIds: oldIds,
    );
  }

  /// Validating stage (#2746): re-reads every persisted question and
  /// transitions it `pending -> approved` when it passes the shared
  /// [QuestionValidator], or `-> needsReview` (with reasons) when it does
  /// not. Questions that cannot be re-read stay pending and are reported
  /// as warnings rather than silently approved.
  Future<_QuestionValidationOutcome> _validateGeneratedQuestions(
    Source source,
    List<String> questionIds,
  ) async {
    final warnings = <String>[];
    if (questionIds.isEmpty) {
      warnings.add('No questions were generated for source ${source.id}');
      return _QuestionValidationOutcome(
        validatedCount: 0,
        needsReviewCount: 0,
        warnings: warnings,
      );
    }

    var validatedCount = 0;
    var needsReviewCount = 0;
    var unsavedCount = 0;
    final seenNormalizedTexts = <String>{};

    for (final questionId in questionIds) {
      final getResult = await _questionRepository.get(questionId);
      final question = getResult.data;
      if (getResult.isFailure || question == null) {
        _logger.w(
          'Could not re-read generated question $questionId for source '
          '${source.id}; leaving it pending (${getResult.error ?? 'not found'})',
        );
        warnings.add(
          'Could not re-read generated question $questionId; left pending',
        );
        continue;
      }

      final reasons = _questionValidator.validateQuestion(
        question,
        seenNormalizedTexts: seenNormalizedTexts,
      );
      if (question.text.normalized.isNotEmpty) {
        seenNormalizedTexts.add(question.text.normalized);
      }
      final targetStatus = _questionValidator.statusForReasons(reasons);

      var saved = true;
      if (question.validationStatus != targetStatus) {
        final updateResult = await _questionRepository.setValidationStatus(
          questionId,
          targetStatus,
        );
        if (updateResult.isFailure) {
          saved = false;
          unsavedCount++;
          _logger.w(
            'Failed to transition question $questionId to '
            '${targetStatus.name}',
            updateResult.error,
          );
          warnings.add(
            'Failed to update validation status for question $questionId',
          );
        }
      }

      if (reasons.isEmpty) {
        if (saved) validatedCount++;
      } else {
        needsReviewCount++;
        warnings.add(
          'Question $questionId failed validation: ${reasons.join(', ')}',
        );
      }
    }

    return _QuestionValidationOutcome(
      validatedCount: validatedCount,
      needsReviewCount: needsReviewCount,
      unsavedCount: unsavedCount,
      warnings: warnings,
    );
  }

  Future<Result<String>> fetchAndScrapeUrl(String url) async {
    final result = await _webScraper.fetchPageContent(url);
    return result.map((page) => page.content);
  }

  Source _updateStatus(Source source, ProcessingStatus status) {
    return source.copyWith(processingStatus: status.name);
  }

  // Some extractors supply only a partial chunk index. Never reconstruct
  // a whole-document prompt from that index unless all text is accounted for.
  static String _studyText(
    String original, List<SourceChunk> chunks, List<SourceChunk> retained,
  ) {
    if (retained.length == chunks.length) return original;
    var offset = 0;
    for (final chunk in chunks) {
      final start = original.indexOf(chunk.text, offset);
      if (start < 0 || original.substring(offset, start).trim().isNotEmpty) {
        return original;
      }
      offset = start + chunk.text.length;
    }
    if (original.substring(offset).trim().isNotEmpty) return original;
    final text = retained.map((c) => c.text).join('\n\n');
    return text.trim().isEmpty ? original : text;
  }

  /// Maximum number of figures listed in a generation prompt (#3987).
  static const int _maxFiguresInPrompt = 20;

  /// A compact, text-only index of the figures extracted from a source
  /// (#3987). Only provenance is listed - page, caption and MIME type - never
  /// the base64-encoded pixel bytes, which would blow the prompt bound. A
  /// text-only model therefore still sees that a figure exists.
  static String _figureIndex(List<SourceFigure> figures) {
    final lines = <String>[];
    for (final figure in figures.take(_maxFiguresInPrompt)) {
      final page =
          figure.pageNumber > 0 ? 'p.${figure.pageNumber}' : 'page unknown';
      final mime =
          figure.mimeType.isNotEmpty ? '${figure.mimeType} image' : 'image';
      final caption = figure.caption.trim();
      lines.add(
        '[Figure $page] ${caption.isNotEmpty ? caption : 'untitled $mime'}',
      );
    }
    final omitted = figures.length - _maxFiguresInPrompt;
    if (omitted > 0) lines.add('[$omitted more figure(s) omitted]');
    return '\n\nFigures extracted from this source (text index, no images):\n'
        '${lines.join('\n')}';
  }

  /// Appends [_figureIndex] to [text] when the source carries figures; a
  /// source without figures produces exactly the previous prompt (#3987).
  static String _withFigureIndex(String text, List<SourceFigure> figures) =>
      figures.isEmpty ? text : '$text${_figureIndex(figures)}';

  /// Serialises the effective chunk list for persistence (#827). Empty lists
  /// persist as `''`, matching the [SourceChunk] storage convention.
  static String _chunksToJson(List<SourceChunk> chunks) {
    if (chunks.isEmpty) return '';
    return jsonEncode(chunks.map((c) => c.toJson()).toList());
  }

  /// Returns [source] with [key] set in its `extractionMeta` JSON, preserving
  /// any existing meta entries. Malformed meta is logged and replaced.
  Source _withExtractionMeta(Source source, String key, Object? value) {
    Map<String, dynamic> meta;
    try {
      final decoded = jsonDecode(
        source.extractionMeta.isNotEmpty ? source.extractionMeta : '{}',
      );
      meta = decoded is Map<String, dynamic>
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (e) {
      _logger.w('Failed to decode extractionMeta for source ${source.id}', e);
      meta = <String, dynamic>{};
    }
    meta[key] = value;
    return source.copyWith(extractionMeta: jsonEncode(meta));
  }

  /// Records a partial stage failure/skip (#1901, #1849) on [source]:
  /// appends [message] to any existing errorMessage, sets [markerKey] in
  /// extractionMeta and persists the result. Returns the persisted source
  /// on success so later stages keep building on the marked copy.
  Future<Result<Source>> _recordStageProblem(
    Source source,
    String markerKey,
    Object? markerValue,
    String message,
  ) async {
    final combinedMessage = source.errorMessage.isEmpty
        ? message
        : '${source.errorMessage} $message';
    final marked = _withExtractionMeta(
      source.copyWith(errorMessage: combinedMessage),
      markerKey,
      markerValue,
    );
    final saveResult = await _saveSource(marked);
    if (saveResult.isFailure) {
      return Result.failure(saveResult.error);
    }
    return Result.success(marked);
  }

  Future<Result<void>> _saveSource(Source source) async {
    final result = await _sourceRepository.save(source.id, source);
    if (result.isFailure) {
      _logger.w('Failed to save source ${source.id}', result.error);
    }
    return result;
  }

  /// Persists a terminal, retryable state for a cancelled run and returns
  /// the failure (#380, #1312).
  ///
  /// Returning on a cancel checkpoint without saving left the source at its
  /// last intermediate status forever, with no error message and no retry
  /// affordance. `failed` is the terminal status the UI already offers a
  /// retry for.
  Future<Result<Source>> _cancelledRunResult(Source source) async {
    final message = _l10n.pipelineErrorCancelled;
    final cancelled = source.copyWith(
      processingStatus: ProcessingStatus.failed.name,
      errorMessage: source.errorMessage.isEmpty
          ? message
          : '${source.errorMessage} $message',
    );
    final saveResult = await _saveSource(cancelled);
    if (saveResult.isFailure) {
      return Result.failure(saveResult.error);
    }
    _logger.d(
      'Pipeline cancelled for source ${source.id}; terminal status persisted',
    );
    return Result.failure(message);
  }

  /// Repository counterpart of [matchesTopicTitle] (#682): an exact
  /// normalized title match always wins; otherwise the longest stored title
  /// containing [topicTitle] on token boundaries wins (ties break on title,
  /// then id), so the result never depends on Hive insertion order.
  Topic? _bestMatchingTopic(
    String topicTitle,
    List<Topic> topics, {
    String subjectId = '',
  }) {
    final normalizedNeedle = topicTitle.normalized;
    if (normalizedNeedle.isEmpty) return null;

    // Scope the match to the source's subject (#2336): a same-titled topic
    // from another subject must not be linked, mirroring the syllabus
    // dedupe in _extractTopicsFromSyllabus. An empty [subjectId] keeps the
    // legacy global search. No global fallback when a subject is given —
    // _findOrCreateTopicId auto-creates under that subject instead.
    final candidates = subjectId.isEmpty
        ? topics
        : topics.where((t) => t.subjectId == subjectId);

    Topic? bestContainment;
    var bestContainmentLength = -1;
    for (final topic in candidates) {
      final normalizedTitle = topic.title.normalized;
      if (normalizedTitle.isEmpty) continue;
      if (normalizedTitle == normalizedNeedle) return topic;
      if (matchesTopicTitle(normalizedTitle, normalizedNeedle)) {
        final length = normalizedTitle.length;
        if (length > bestContainmentLength ||
            (length == bestContainmentLength &&
                bestContainment != null &&
                (normalizedTitle.compareTo(
                      bestContainment.title.normalized,
                    ) <
                    0 ||
                    (normalizedTitle == bestContainment.title.normalized &&
                        topic.id.compareTo(bestContainment.id) < 0)))) {
          bestContainment = topic;
          bestContainmentLength = length;
        }
      }
    }
    return bestContainment;
  }

  /// Returns the id of the stored topic matching [topicTitle], or
  /// auto-creates and links a new one under [subjectId] when allowed.
  Future<String> _findOrCreateTopicId(
    String topicTitle,
    String subjectId,
    String description,
  ) async {
    try {
      final topicsResult = await _topicRepository.getAll();
      final topicMatch = _bestMatchingTopic(
        topicTitle,
        topicsResult.data ?? [],
        subjectId: subjectId,
      );
      if (topicMatch != null) return topicMatch.id;

      if (subjectId.isNotEmpty) {
        final newTopic = Topic(
          id: IdGenerator.generate('topic'),
          subjectId: subjectId,
          title: topicTitle,
          description: description,
          syllabusText: '',
        );
        final createResult = await _topicRepository.create(newTopic);
        if (createResult.isFailure) {
          _logger.w(
            'Failed to auto-create topic "$topicTitle" under subject $subjectId',
            createResult.error,
          );
          // Do not link or return a topic id that was never persisted.
          return '';
        }
        final subjectInitResult = await _subjectRepository.init();
        if (subjectInitResult.isFailure) {
          _logger.w(
            'Failed to initialize subject repository for linking topic "$topicTitle"',
            subjectInitResult.error,
          );
          return '';
        }
        final linkResult = await _subjectRepository.addTopicToSubject(
          subjectId,
          newTopic.id,
        );
        if (linkResult.isFailure) {
          _logger.w(
            'Failed to link auto-created topic "$topicTitle" to subject $subjectId',
            linkResult.error,
          );
          return '';
        }
        _logger.i('Auto-created topic "$topicTitle" under subject $subjectId');
        return newTopic.id;
      }
    } catch (e) {
      _logger.w('Failed to resolve topic "$topicTitle"', e);
    }

    return '';
  }

  /// Resolves the classifier's answer to one of [possibleTopics] by exact
  /// normalized key equality, then to a stored topic id.
  ///
  /// The classifier now answers with a candidate key (structured choice), so
  /// the answer either is a candidate or is not a usable answer: no
  /// substring/containment guessing is applied to it (#3304). Legacy stored
  /// titles are still matched on token boundaries inside
  /// [_findOrCreateTopicId] (#682).
  Future<String> _resolveClassifiedTopic(
    String classifiedTopicName,
    List<String> possibleTopics,
    String subjectId,
  ) async {
    if (classifiedTopicName.isEmpty) return '';

    final normalizedAnswer = classifiedTopicName.normalized;
    final topicTitle = possibleTopics.firstWhere(
      (candidate) => candidate.normalized == normalizedAnswer,
      orElse: () => '',
    );
    if (topicTitle.isEmpty) return '';

    return _findOrCreateTopicId(
      topicTitle,
      subjectId,
      'Auto-created from content classification',
    );
  }

  /// Multi-topic assignment: resolves every classifier-provided topic name to
  /// a persisted topic id (reusing existing topics, auto-creating missing ones
  /// under [subjectId]). Each name goes through [_resolveClassifiedTopic], so
  /// only exact candidate-key equality (then token-boundary matching against
  /// stored titles) decides a match - never substring containment. Topics
  /// whose create fails are skipped so no phantom ids are returned. Order
  /// follows [topicNames].
  Future<List<String>> resolveClassifiedTopics({
    required List<String> topicNames,
    required List<String> possibleTopics,
    required String subjectId,
  }) async {
    if (topicNames.isEmpty) return const [];
    try {
      final topicsResult = await _topicRepository.getAll();
      if (topicsResult.isFailure) {
        _logger.w(
          'Failed to load topics for multi-topic resolve',
          topicsResult.error,
        );
        return const [];
      }
    } catch (e) {
      _logger.w('Failed to load topics for multi-topic resolve', e);
      return const [];
    }
    final ids = <String>[];
    for (final name in topicNames) {
      final id = await _resolveClassifiedTopic(name, possibleTopics, subjectId);
      if (id.isNotEmpty && !ids.contains(id)) ids.add(id);
    }
    return ids;
  }

  Future<String> _autoDetectSubjectId(
    String text,
    String classificationModelId,
  ) async {
    final result = await detectSubject(
      text: text,
      classificationModelId: classificationModelId,
    );
    if (result.isFailure) {
      _logger.w('Subject auto-detect found no match; keeping explicit subject');
      return '';
    }
    return result.data ?? '';
  }

  /// Matches candidate topics against a classifier answer by exact normalized
  /// equality, falling back to whole-token matching for legacy stored titles
  /// ([matchesTopicTitle]). Raw substring containment is never used: a short
  /// needle would match everywhere and first-in-list would win by accident
  /// (#3304, architect substring-classification-candidates direction).
  static List<String> matchTopicNames(
    String response,
    List<String> possibleTopics,
  ) {
    final answer = response.normalized;
    if (answer.isEmpty || possibleTopics.isEmpty) return const [];
    final matched = <String>[];
    for (final topic in possibleTopics) {
      final candidate = topic.normalized;
      if (candidate.isEmpty) continue;
      if (candidate == answer || matchesTopicTitle(response, topic)) {
        matched.add(topic);
      }
    }
    return matched;
  }

  /// Pure subject matcher: returns the id of the first subject whose
  /// normalized name or code equals [text] or occurs in it as whole tokens.
  /// Returns '' when nothing matches. Pure helper for unit tests.
  static String matchSubjectId(String text, List<Subject> subjects) {
    final needle = text.normalized;
    if (needle.isEmpty || subjects.isEmpty) return '';
    for (final subject in subjects) {
      final name = subject.name.normalized;
      if (name.isNotEmpty &&
          (name == needle || matchesTopicTitle(text, subject.name))) {
        return subject.id;
      }
      final code = (subject.code ?? '').normalized;
      if (code.isNotEmpty &&
          (code == needle || matchesTopicTitle(text, subject.code ?? ''))) {
        return subject.id;
      }
    }
    return '';
  }

  /// Auto-detects the subject for [text]: whole-token keyword matching
  /// against known subjects first, then one structured LLM choice over the
  /// candidate list (the model picks a candidate key; prose is never scraped
  /// for a subject name). Returns a [Result] with the subject id or a failure
  /// (never throws). The caller keeps the explicit subject when detection
  /// fails.
  Future<Result<String>> detectSubject({
    required String text,
    List<Subject>? subjects,
    String? classificationModelId,
  }) async {
    try {
      final known = subjects ?? await _loadAllSubjects();
      if (known.isEmpty) {
        return Result.failure('No subjects available for auto-detect');
      }
      final keywordHit = matchSubjectId(text, known);
      if (keywordHit.isNotEmpty) return Result.success(keywordHit);
      final modelId = classificationModelId ?? '';
      if (modelId.isEmpty) {
        return Result.failure(
          'No subject keyword match and no model for LLM fallback',
        );
      }
      final criteria = {
        for (final (index, subject) in known.indexed) 's$index': subject.name,
        'unsure': 'No listed subject clearly matches the content.',
      };
      final excerpt = text.length > 2000 ? text.substring(0, 2000) : text;
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.classifyUserPrompt(
        criteria.entries
            .map((entry) => '${entry.key}: ${entry.value}')
            .join('\n'),
        excerpt,
      );
      final chatResult = await _llmService.chat(
        message: prompt,
        modelId: modelId,
        systemPrompt: l10n.classifySystemPrompt,
        feature: _feature,
        taskType: _feature,
      );
      if (chatResult.isFailure) {
        _logger.w('Subject auto-detect LLM fallback failed', chatResult.error);
        return Result.failure(chatResult.error ?? 'Subject LLM fallback failed');
      }
      final choice = parseClassifierResponse(
        chatResult.data ?? '',
        criteria,
      );
      if (choice == null) {
        return Result.failure('LLM subject pick was not a valid candidate');
      }
      final index = int.parse(choice.key.substring(1));
      return Result.success(known[index].id);
    } catch (e) {
      _logger.w('Subject auto-detect failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<List<Subject>> _loadAllSubjects() async {
    try {
      await _subjectRepository.init();
      final result = await _subjectRepository.getAll();
      if (result.isFailure) {
        _logger.w('Failed to load subjects for auto-detect', result.error);
        return const [];
      }
      return result.data ?? const [];
    } catch (e) {
      _logger.w('Failed to load subjects for auto-detect', e);
      return const [];
    }
  }

  Future<List<String>> _generateQuestionsChunked({
    required List<SourceChunk> chunks,
    required String subjectId,
    required String topicId,
    required String sourceId,
    required String studentId,
    required String generationModelId,
    QuestionDataValidator? validator,
    List<String> allowedTypes = _defaultAllowedTypes,
  }) async {
    final questionIds = <String>[];
    // Shared between the chunked pass and the single-call fallback so the
    // fallback cannot recreate a question the chunked pass already stored
    // (#936).
    final seenTexts = <String>{};
    try {
        final chunkResults = await _chunkedProcessor.generateQuestionsFromChunks(
          chunks: chunks,
          modelId: generationModelId,
          questionParser: QuestionParser(),
          // Caps inside the processor must count only questions this
          // pipeline would actually persist (#1776).
          questionValidator: (qData) => _isValidGeneratedQuestion(
            qData,
            validator: validator,
            allowedTypes: allowedTypes,
          ),
        );

      for (final chunkResult in chunkResults) {
        final qData = chunkResult.questionData;
        try {
          final text = qData['text'] as String? ?? '';

          // #1903: validate before dedupe. Marking a text as seen before
          // validation dropped a later valid question with the same text
          // when the first occurrence was invalid. A text is only marked
          // seen once it has been validated and persisted (below).
          if (!_isValidGeneratedQuestion(qData, validator: validator, allowedTypes: allowedTypes)) {
            _logger.w('Skipping invalid question: $text');
            continue;
          }

          final normalizedText = text.normalized;
          if (seenTexts.contains(normalizedText)) {
            _logger.d('Skipping duplicate question: $text');
            continue;
          }

          final qId = IdGenerator.generate('q');
          final typeStr = qData['type'] as String? ?? 'singleChoice';
          final questionType = _parseQuestionType(typeStr) ?? QuestionType.singleChoice;
          final options = (qData['options'] as List<dynamic>?)?.cast<String>() ?? [];
          final correctAnswer = qData['correctAnswer'] as String? ?? '';
          final acceptableAnswers = qData['acceptableAnswers'] != null
              ? List<String>.from(qData['acceptableAnswers'] as List)
              : (correctAnswer.isNotEmpty ? [correctAnswer] : <String>[]);

          final question = Question(
            id: qId,
            text: text,
            type: questionType,
            subjectId: subjectId,
            topicId: topicId,
            sourceIds: [sourceId],
            options: options,
            // Truthful provenance so the Question Bank can distinguish
            // AI-generated content from student-authored questions
            // (agent_must_read.md §9; vision_next_term.md §4.3).
            model: generationModelId.isEmpty ? null : generationModelId,
            tags: ['chunk_${chunkResult.chunkIndex}'],
            markscheme: Markscheme(
              questionId: qId,
              correctAnswer: correctAnswer,
              explanation: qData['explanation'] as String?,
              acceptableAnswers: acceptableAnswers,
            ),
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            // AI-generated artefacts must be marked as unvalidated until a
            // human/validator reviews them (vision_next_term.md §4.3;
            // agent_must_read.md §9: content must not be blindly trusted).
            validationStatus: ValidationStatus.pending,
          );
          final result = await _questionRepository.create(question);
          if (result.isSuccess) {
            // #1903: only a persisted question occupies the seen slot.
            seenTexts.add(normalizedText);
            questionIds.add(qId);
          } else {
            _failedQuestionSaveCount++;
            _logger.w(
              'Failed to persist generated question $qId for source $sourceId',
              result.error,
            );
          }
        } catch (e) {
          // Per-item guard (#936): one malformed LLM item (e.g. a non-string
          // `type` or `options`) must not discard the ids of questions
          // already persisted from earlier items.
          _logger.w(
            'Skipping malformed generated question from chunk '
            '${chunkResult.chunkIndex}',
            e,
          );
          continue;
        }
      }
    } catch (e) {
      _logger.w('Chunked question generation failed, falling back to per-chunk calls', e);
      // Merge instead of replace (#936): ids already persisted stay linked
      // to the source, and [seenTexts] stops the fallback recreating them.
      // One call per chunk, so no prompt outgrows the model's context.
      for (final chunk in chunks) {
        questionIds.addAll(await _generateQuestions(
          chunk.text,
          subjectId,
          topicId,
          sourceId,
          studentId,
          generationModelId,
          validator: validator,
          allowedTypes: allowedTypes,
          seenNormalizedTexts: seenTexts,
        ));
      }
      return questionIds;
    }
    return questionIds;
  }

  /// Extracts topic names from a syllabus via the LLM.
  ///
  /// The reply must be a bare JSON array of strings (a ```json fence is
  /// tolerated). Anything else - a prose answer, markdown bullets, a
  /// trailing comma, non-string entries - is a schema mismatch and returns
  /// [Result.failure]: per the architect redirect on #2234 the pipeline
  /// records the stage problem and creates zero topics instead of persisting
  /// guessed names. An empty list is returned only when the model actually
  /// replied `[]`.
  /// Parses a model reply into topic names, shared by syllabus extraction
  /// and content-based topic suggestion (#3946).
  ///
  /// Only a JSON array of strings is accepted: prose, markdown bullets and a
  /// trailing comma are rejected instead of being guessed at.
  Result<List<String>> _parseTopicList(String response) {
    final cleaned = response
        .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
        .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
        .trim();

    final List<String> topicNames;
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is! List) {
        _logger.w(
          'LLM topic list is ${decoded.runtimeType}, expected a JSON array',
        );
        return Result.failure('Topic list was not a JSON array');
      }
      if (decoded.any((entry) => entry is! String)) {
        _logger.w('LLM topic list contains non-string entries');
        return Result.failure('Topic list contained non-string entries');
      }
      topicNames = decoded
          .cast<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (decoded.isNotEmpty && topicNames.isEmpty) {
        _logger.w('LLM topic list contains only blank names');
        return Result.failure('Topic list contained only blank names');
      }
    } catch (e) {
      _logger.w('Failed to decode LLM topic list JSON', e);
      return Result.failure('Topic list was not valid JSON: $e');
    }
    return Result.success(topicNames);
  }

  /// Proposes topic names for a subject that has none yet (#3946).
  ///
  /// Reuses the validated JSON-array contract of syllabus extraction; the
  /// caller persists the names and classifies against them.
  Future<Result<List<String>>> _suggestTopicsFromContent(
    String content,
    String classificationModelId,
  ) async {
    try {
      final prompt = 'Propose 1 to 5 short topic names that organize the following '
          'study material. Reply with a JSON array of strings only, '
          'e.g. ["Algebra", "Geometry"]. No prose, no markdown, no numbering '
          'and no trailing commas.'
          '\n\nContent:\n$content';

      final result = await _llmService.chat(
        message: prompt,
        modelId: classificationModelId,
        systemPrompt: 'You are a curriculum organizer. Reply with only a JSON '
            'array of topic-name strings; any other output shape is rejected.',
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) {
        _logger.w('Topic suggestion LLM call failed', result.error);
        return Result.failure(result.error ?? 'Topic suggestion failed');
      }
      return _parseTopicList(result.data!.trim());
    } catch (e) {
      _logger.w('Topic suggestion failed', e);
      return Result.failure('Topic suggestion failed: $e');
    }
  }

  Future<Result<List<String>>> _extractTopicsFromSyllabus(
    String content,
    String subjectId,
    String classificationModelId,
  ) async {
    try {
      final prompt = 'Extract a list of topic names from the following syllabus content. '
          'Reply with a JSON array of strings only, e.g. ["Algebra", "Geometry"]. '
          'No prose, no markdown, no numbering and no trailing commas.'
          '\n\nContent:\n$content';

      final result = await _llmService.chat(
        message: prompt,
        modelId: classificationModelId,
        systemPrompt: 'You are a syllabus parser. Reply with only a JSON array of '
            'topic-name strings; any other output shape is rejected.',
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) {
        _logger.w('Syllabus topic extraction LLM call failed', result.error);
        return Result.failure(result.error ?? 'Topic extraction failed');
      }

      final response = result.data!.trim();
      final parsed = _parseTopicList(response);
      if (parsed.isFailure) return parsed;
      final topicNames = parsed.data!;

      if (topicNames.isEmpty) return Result.success(const []);

      // Dedupe within the extracted list first so the same syllabus name
      // stated twice does not create two topics (#340).
      final seenNames = <String>{};
      final uniqueNames = <String>[];
      for (final name in topicNames) {
        if (seenNames.add(name.normalized)) uniqueNames.add(name);
      }

      final createdIds = <String>[];
      // First persistence error, surfaced when no listed topic survived
      // (#3714): a source must not complete cleanly with zero topics.
      String? firstPersistenceError;
      final topicInitResult = await _topicRepository.init();
      if (topicInitResult.isFailure) {
        _logger.w(
          'Failed to initialize topic repository for syllabus dedupe',
          topicInitResult.error,
        );
        return Result.failure(
          'Topic repository unavailable for syllabus dedupe: ${topicInitResult.error}',
        );
      }
      final existingResult = await _topicRepository.getAll();
      if (existingResult.isFailure) {
        _logger.w(
          'Failed to load existing topics for syllabus dedupe',
          existingResult.error,
        );
      }
      final existingTopics = existingResult.data ?? <Topic>[];
      final subjectInitResult = await _subjectRepository.init();
      if (subjectInitResult.isFailure) {
        _logger.w(
          'Failed to initialize subject repository for syllabus dedupe',
          subjectInitResult.error,
        );
        // Never treat a storage failure as "no existing topics": that would
        // silently disable dedupe and create duplicates (architect marker
        // init-throws-contract).
        return Result.failure(
          'Subject repository unavailable for syllabus dedupe: ${subjectInitResult.error}',
        );
      }

      for (final name in uniqueNames) {
        final normalized = name.normalized;
        // Reuse the existing topic when the normalized title already
        // exists under this subject instead of creating a duplicate (#340).
        final existingMatch = existingTopics.where(
          (t) => t.subjectId == subjectId && t.title.normalized == normalized,
        ).firstOrNull;
        if (existingMatch != null) {
          final reuseLink = await _subjectRepository.addTopicToSubject(
            subjectId,
            existingMatch.id,
          );
          if (reuseLink.isFailure) {
            _logger.w(
              'Failed to link existing syllabus topic "$name" to subject $subjectId',
              reuseLink.error,
            );
            firstPersistenceError ??= reuseLink.error;
            continue;
          }
          createdIds.add(existingMatch.id);
          continue;
        }
        final topic = Topic(
          id: IdGenerator.generate('topic'),
          subjectId: subjectId,
          title: name,
          description: 'Auto-created from syllabus upload',
          // Syllabus edge: stamp the syllabus excerpt onto the topic so
          // the topic can be traced back to its syllabus source.
          syllabusText: content.length > 500
              ? content.substring(0, 500)
              : content,
        );
        final createResult = await _topicRepository.create(topic);
        if (createResult.isFailure) {
          _logger.w(
            'Failed to auto-create syllabus topic "$name" under subject $subjectId',
            createResult.error,
          );
          // Skip topics that were not persisted; their ids must not be
          // linked to the subject or returned to the caller.
          firstPersistenceError ??= createResult.error;
          continue;
        }
        final linkResult = await _subjectRepository.addTopicToSubject(
          subjectId,
          topic.id,
        );
        if (linkResult.isFailure) {
          _logger.w(
            'Failed to link syllabus topic "$name" to subject $subjectId',
            linkResult.error,
          );
          // The topic was created but never linked; do not report it as
          // an extracted topic for this subject (#340).
          firstPersistenceError ??= linkResult.error;
          continue;
        }
        createdIds.add(topic.id);
        _logger.i('Auto-created syllabus topic "$name" under subject $subjectId');
      }

      // #3714: names were listed but none persisted. Report a failure so the
      // caller records the stage problem instead of a clean empty success;
      // partial success keeps returning the topics that did survive.
      if (createdIds.isEmpty && uniqueNames.isNotEmpty) {
        _logger.w(
          'No syllabus topics could be persisted for subject $subjectId '
          '(${uniqueNames.length} listed)',
        );
        return Result.failure(
          firstPersistenceError ?? 'No syllabus topics could be persisted',
        );
      }

      return Result.success(createdIds);
    } catch (e) {
      _logger.w('Failed to extract topics from syllabus', e);
      return Result.failure(e.toString());
    }
  }

  Future<String> _generateSummary(
    String content,
    String summarizationModelId,
  ) async {
    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.summarizeUserPrompt(content);

      final result = await _llmService.chat(
        message: prompt,
        modelId: summarizationModelId,
        systemPrompt: l10n.summarizeSystemPrompt,
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) return '';
      final response = result.data!;

      return response.trim();
    } catch (e) {
      _logger.w('Summary generation failed', e);
      return '';
    }
  }

  QuestionType? _parseQuestionType(String typeStr) =>
      QuestionValidator.parseQuestionType(typeStr);

  static const List<String> _defaultAllowedTypes =
      QuestionValidator.defaultAllowedTypes;

  Future<List<String>> _generateQuestions(
    String content,
    String subjectId,
    String topicId,
    String sourceId,
    String studentId,
    String generationModelId, {
    QuestionDataValidator? validator,
    List<String> allowedTypes = _defaultAllowedTypes,
    Set<String>? seenNormalizedTexts,
  }) async {
    final questionIds = <String>[];
    // Shared with the caller and added to, so neither the chunked pass nor an
    // earlier fallback call can have its questions saved twice (#936).
    final seenTexts = seenNormalizedTexts ?? <String>{};
    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.generateQuestionUserPrompt(content);

      final result = await _llmService.chat(
        message: prompt,
        modelId: generationModelId,
        systemPrompt: l10n.generateQuestionSystemPrompt,
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) return [];
      final response = result.data!;

      final parsed = _parseQuestionResponse(response);
      // Validate before capping (#1776): invalid items must not consume
      // the per-chunk cap. The cap then bounds valid questions only;
      // overflow is dropped, not queued.
      final valid = parsed
          .where(
            (qData) => _isValidGeneratedQuestion(
              qData,
              validator: validator,
              allowedTypes: allowedTypes,
            ),
          )
          .toList();
      final clamped = valid.take(ChunkedContentProcessor.maxQuestionsPerChunk).toList();
      if (valid.length > ChunkedContentProcessor.maxQuestionsPerChunk) {
        _logger.i(
          'Clamping ${valid.length} valid generated questions to per-chunk cap of '
          '${ChunkedContentProcessor.maxQuestionsPerChunk}; overflow dropped',
        );
      }
      for (final qData in clamped) {
        if (!_isValidGeneratedQuestion(qData, validator: validator, allowedTypes: allowedTypes)) {
          _logger.w('Skipping invalid question: ${qData['text']}');
          continue;
        }
        final normalizedText = (qData['text'] as String? ?? '').normalized;
        if (seenTexts.contains(normalizedText)) {
          _logger.d('Skipping duplicate question: ${qData['text']}');
          continue;
        }
        final qId = IdGenerator.generate('q');
        final typeStr = qData['type'] as String? ?? 'singleChoice';
        final questionType = _parseQuestionType(typeStr) ?? QuestionType.singleChoice;
        final options = (qData['options'] as List<dynamic>?)?.cast<String>() ?? [];
        final correctAnswer = qData['correctAnswer'] as String? ?? '';
        final acceptableAnswers = qData['acceptableAnswers'] != null
            ? List<String>.from(qData['acceptableAnswers'] as List)
            : (correctAnswer.isNotEmpty ? [correctAnswer] : <String>[]);

        final question = Question(
          id: qId,
          text: qData['text'] as String? ?? '',
          type: questionType,
          subjectId: subjectId,
          topicId: topicId,
          sourceIds: [sourceId],
          options: options,
          // Truthful provenance so the Question Bank can distinguish
          // AI-generated content from student-authored questions
          // (agent_must_read.md §9; vision_next_term.md §4.3).
          model: generationModelId.isEmpty ? null : generationModelId,
          markscheme: Markscheme(
            questionId: qId,
            correctAnswer: correctAnswer,
            explanation: qData['explanation'] as String?,
            acceptableAnswers: acceptableAnswers,
          ),
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          // AI-generated artefacts must be marked as unvalidated until a
          // human/validator reviews them (vision_next_term.md §4.3;
          // agent_must_read.md §9: content must not be blindly trusted).
          validationStatus: ValidationStatus.pending,
        );
        final result = await _questionRepository.create(question);
        if (result.isSuccess) {
          seenTexts.add(normalizedText);
          questionIds.add(qId);
        } else {
          _failedQuestionSaveCount++;
          _logger.w(
            'Failed to persist generated question $qId for source $sourceId',
            result.error,
          );
        }
      }
    } catch (e) {
      _logger.w('Question generation failed', e);
    }
    return questionIds;
  }

  /// Generation-time structural check (#2746): delegates to the shared
  /// [QuestionValidator] so generation and the validating stage enforce
  /// identical rules.
  bool _isValidGeneratedQuestion(
    Map<String, dynamic> qData, {
    QuestionDataValidator? validator,
    List<String> allowedTypes = _defaultAllowedTypes,
  }) =>
      _questionValidator.isValidData(
        qData,
        allowedTypes: allowedTypes,
        extraValidator: validator,
      );

  List<Map<String, dynamic>> _parseQuestionResponse(String response) {
    try {
      final cleaned = response
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();
      final decoded = jsonDecode(cleaned);
      if (decoded is List) {
        return decoded.cast<Map<String, dynamic>>();
      }
      if (decoded is Map && decoded['questions'] is List) {
        return List<Map<String, dynamic>>.from(decoded['questions']);
      }
    } catch (e) {
      _logger.w('Failed to parse question response', e);
    }
    return [];
  }

  void dispose() {
    _webScraper.dispose();
    _documentExtractor.dispose();
  }
}
