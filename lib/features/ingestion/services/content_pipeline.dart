import 'dart:async' show Completer;
import 'dart:convert';
import 'dart:io' show Directory, File;
import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_storage_config.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/utils/classifier_choice.dart';
import 'package:studyking/core/utils/local_file_uri.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/topic_title_matcher.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/untrusted_content.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/features/ingestion/data/models/generated_question.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/lessons/services/slide_deck_generator.dart';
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

/// Local-file byte access used when hashing `file://` content (#3402).
///
/// Hashing must never buffer a whole upload: [length] is a metadata stat
/// (zero bytes read) used to enforce [DocumentExtractor.maxInputBytes]
/// before reading, and [openRead] streams the bytes in bounded chunks.
/// Injectable so tests can prove both without multi-megabyte fixtures.
class ContentHashFileReader {
  const ContentHashFileReader();

  Future<int> length(String path) => File(path).length();

  Stream<List<int>> openRead(String path) => File(path).openRead();
}

class ContentPipeline {
  /// A classifier confidence as stored data and log text, never shown as is.
  static String _confidenceText(double confidence) =>
      confidence.toStringAsFixed(2);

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
  final SemanticChunkIndex? _semanticIndex;
  final SubjectRepository _subjectRepository;
  final QuestionValidator _questionValidator;
  final ContentHashFileReader _contentHashFileReader;
  final String _localeName;
  final String _feature;

  /// Resolves the app-owned directory a picked file is copied into before its
  /// path is persisted as source content (#2471). Injectable so tests never
  /// touch path_provider.
  final Future<Directory> Function() _sourceFilesDirectory;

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
    ContentHashFileReader? contentHashFileReader,
    required String transcriptionModelId,
    required String localeName,
    AsrEngine? asrEngine,
    String feature = 'pdf_ingestion',
    SemanticChunkIndex? semanticIndex,
    Future<Directory> Function()? sourceFilesDirectory,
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
        _semanticIndex = semanticIndex,
        _subjectRepository = subjectRepository ?? SubjectRepository(),
        _questionValidator = questionValidator ?? const QuestionValidator(),
        _contentHashFileReader =
            contentHashFileReader ?? const ContentHashFileReader(),
        _localeName = localeName,
        _feature = feature,
        _sourceFilesDirectory =
            sourceFilesDirectory ?? _defaultSourceFilesDirectory;

  static Future<Directory> _defaultSourceFilesDirectory() async =>
      Directory(await StorageConfig.sourcesDirectoryPath());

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

  /// Generated questions persisted without topic attribution during the
  /// current run (#3782). Mastery rows are keyed by topic, so unattributed
  /// questions all collapse into one shared row; the count is surfaced on
  /// the source instead of only being logged.
  int _questionsSavedWithoutTopic = 0;

  /// LLM calls that failed in the single-chunk helpers ([_generateSummary],
  /// [_generateQuestions]) during the current run (#2530). Classification
  /// runs through the chunked processor, whose failures already land in
  /// `failedChunkCount`; the helpers return a `Result` instead of silently
  /// returning empty data, and every failure is counted here so the
  /// completion gate sees it alongside that count. Reset at the start of
  /// each run.
  int _failedSingleCallCount = 0;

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
    PageMetadata? pageMetadata,
    String? pickedFilePath,
  }) async {
    // #3496: a `file://` content is only read when it is exactly the path the
    // file picker provided. Pasted/restored strings never reach the file.
    if (firstUntrustedLocalFileUri([content, sourceUrl], pickedFilePath) !=
        null) {
      _logger.w(
        'Refusing to ingest a local file reference that did not come from '
        'the file picker',
      );
      return Result.failure(untrustedLocalFileUriMessage);
    }
    try {
      // #2471: a picked file arrives as a `file://` cache path on
      // Android/iOS. Copy it into app-owned storage first so the saved
      // source never references a path that disappears with the cache.
      // The copy is made by the app from the picked file, so it is as
      // trusted as the picked path itself (#3496).
      final durableContent = await _durableSourceContent(content);
      final contentHash = await _computeContentHash(
        durableContent,
        pickedFilePath: durableContent == content
            ? pickedFilePath
            : durableContent.substring('file://'.length),
      );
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
      // Only a completed source blocks re-upload (#343): a failed or
      // pending attempt with the same hash is retryable, not a duplicate.
      var duplicate = duplicates.completed;
      if (duplicate == null) {
        final canonicalResult = await _findDuplicateByCanonicalUrl(
          pageMetadata?.canonicalUrl,
          studentId: studentId,
        );
        if (canonicalResult.isFailure) {
          _logger.w(
            'Failed to check for duplicate content by canonical URL',
            canonicalResult.error,
          );
          return Result.failure(canonicalResult.error);
        }
        duplicate = canonicalResult.data;
      }
      if (duplicate != null) {
        return Result.failure(
          'DUPLICATE:${duplicate.id}:${duplicate.title}',
        );
      }
      final source = Source(
        id: IdGenerator.generate('src'),
        title: title,
        type: type,
        content: durableContent,
        subjectId: subjectId,
        topicId: topicId,
        syllabusId: syllabusId,
        sourceUrl: sourceUrl,
        studentId: studentId,
        language: language,
        processingStatus: ProcessingStatus.pending.name,
        createdAt: DateTime.now(),
        contentHash: contentHash,
        extractionMeta: SourceExtractionMeta.empty
            .withPageMetadata(pageMetadata)
            .encode(),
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

  /// Returns [content] as a durable value for [Source.content] (#2471).
  ///
  /// When [content] is a `file://` URI for a local file, the file is copied
  /// into the app-owned sources directory and the copy's URI is returned, so
  /// a saved source keeps working after the picker cache is evicted. Pasted
  /// text, URLs, and paths already inside the app-owned directory are
  /// returned unchanged. A missing source file is left as-is (extraction
  /// reports it explicitly); a copy failure propagates to [processUpload],
  /// which fails instead of silently persisting a cache path.
  Future<String> _durableSourceContent(String content) async {
    if (kIsWeb || !content.startsWith('file://')) return content;
    final path = content.substring('file://'.length);
    final file = File(path);
    if (!await file.exists()) return content;
    final directory = await _sourceFilesDirectory();
    if (p.isWithin(directory.path, path)) return content;
    // Deterministic name from the bytes keeps duplicate detection working:
    // re-picking the same file maps to the same durable path (and hash).
    // Streamed digest, never buffering the whole upload (#3402).
    final digest = (await sha256.bind(file.openRead()).first).toString();
    final target = File(p.join(directory.path, '$digest${p.extension(path)}'));
    if (!await target.exists()) {
      await file.copy(target.path);
    }
    return 'file://${target.path}';
  }

  /// Hashes the material a source actually represents (#1313).
  ///
  /// File uploads carry a `file://` URI as [content]; hashing that string
  /// only covers the path, so a changed file at the same path looked like a
  /// duplicate and a moved file looked new. Hash the file bytes instead,
  /// falling back to the URI hash when the file cannot be read (extraction
  /// will surface a readable error for that case anyway).
  ///
  /// The upload is never buffered whole (#3402): [DocumentExtractor]'s
  /// byte ceiling is checked from the file length first - a metadata stat
  /// that reads zero bytes - and accepted files are hashed from a streamed
  /// read. A file above the ceiling is hashed by URI only; extraction still
  /// rejects it with the canonical `file_too_large` message, so the pipeline
  /// and the extractor cannot disagree about the limit.
  Future<String> _computeContentHash(
    String content, {
    String? pickedFilePath,
  }) async {
    // #3496: only the exact path the file picker provided may be opened;
    // any other `file://` string is hashed as text, never read from disk.
    if (!kIsWeb && isTrustedLocalFileUri(content, pickedFilePath)) {
      final path = content.substring('file://'.length);
      try {
        final length = await _contentHashFileReader.length(path);
        if (length > _documentExtractor.maxInputBytes) {
          _logger.w(
            'Not hashing "${redactPath(path)}" ($length bytes): above the '
            '${_documentExtractor.maxInputBytes}-byte ingestion ceiling; '
            'hashing the URI instead',
          );
          return sha256.convert(utf8.encode(content)).toString();
        }
        return (await sha256.bind(_contentHashFileReader.openRead(path)).first)
            .toString();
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
      case ResultErrorKind.invalidValue:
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
    PageMetadata? pageMetadata,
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
    bool keepOldQuestions = false,
    // #3335: reprocessing a source that already has extracted text must
    // not run that text through media extraction again (an image would be
    // OCR'd on its own OCR output). When non-null the text is used as the
    // extraction result and the stored content/contentHash are kept.
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) {
    final runToken = cancelToken ?? PipelineCancelToken();
    _latestRunToken = runToken;
    // #3371: a reprocess queued behind another run must be cancellable by
    // the source it owns even before it starts. Otherwise deleting the
    // source cancels nothing and the run re-creates the row when it starts.
    if (existingSourceId != null) {
      _runSourceIds[runToken] = existingSourceId;
    }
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
        pageMetadata: pageMetadata,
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
        keepOldQuestions: keepOldQuestions,
        reuseExtractedText: reuseExtractedText,
        pickedFilePath: pickedFilePath,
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
    PageMetadata? pageMetadata,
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
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    String? pickedFilePath,
    required PipelineCancelToken runToken,
  }) async {
    if (runToken.isCancelled) {
      // A cancel issued while this run was queued: never create a source
      // for work the student already cancelled (#484).
      _logger.d('Pipeline run cancelled before starting');
      return Result.failure(_l10n.pipelineErrorCancelled);
    }
    // #3496: reject an untrusted `file://` reference before the content hash
    // (or any extraction stage) opens the file. Only a path the file picker
    // produced for this run is trusted. A reuse run never opens the file (it
    // processes already-extracted text), so stored sources keep reprocessing.
    if (reuseExtractedText == null &&
        firstUntrustedLocalFileUri([content, sourceUrl], pickedFilePath) !=
            null) {
      _logger.w(
        'Refusing to ingest a local file reference that did not come from '
        'the file picker',
      );
      return Result.failure(untrustedLocalFileUriMessage);
    }
    var sourceId = existingSourceId ?? IdGenerator.generate('src');
    // Register the source this run owns before any await (#2602): a delete
    // arriving mid-run must find and cancel exactly this token.
    _runSourceIds[runToken] = sourceId;
    _failedSingleCallCount = 0;
    Source source;
    // #4146: the stored failed/pending row a retry writes over.
    Source? retriedSource;
    try {
      final contentHash = await _computeContentHash(
        content,
        pickedFilePath: pickedFilePath,
      );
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
        var duplicate = duplicates.completed;
        if (duplicate == null) {
          final canonicalResult = await _findDuplicateByCanonicalUrl(
            pageMetadata?.canonicalUrl,
            studentId: studentId,
          );
          if (canonicalResult.isFailure) {
            _logger.w(
              'Failed to check for duplicate content by canonical URL',
              canonicalResult.error,
            );
            return Result.failure(canonicalResult.error);
          }
          duplicate = canonicalResult.data;
        }
        // The retryable source is reused below, not rejected as a duplicate.
        if (duplicate != null &&
            duplicate.id != sourceId &&
            duplicate.id != duplicates.retryable?.id) {
          return Result.failure(
            'DUPLICATE:${duplicate.id}:${duplicate.title}',
          );
        }
        final retryable = duplicates.retryable;
        if (retryable != null) {
          _logger.i(
            'Reusing failed/pending source ${retryable.id} for retry '
            'instead of creating a duplicate record',
          );
          sourceId = retryable.id;
          retriedSource = retryable;
          if (oldQuestionIds.isEmpty) {
            // The replacement supersedes this bank only once it is saved
            // (#338); without the snapshot it would be orphaned (#4146).
            oldQuestionIds = List<String>.from(retryable.generatedQuestionIds);
          }
          // The run now owns the reused source id, not the generated one.
          _runSourceIds[runToken] = sourceId;
        }
      }
      // #1898: a reprocess must start from the stored source so topic /
      // syllabus links, createdAt and already-generated artefacts survive
      // unless this run regenerates them. Building a fresh Source here
      // wiped all of those when save() replaced the stored row.
      // A retry (#4146) starts from the matched row the same way.
      Source? existingSource = retriedSource;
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
              extractionMeta: SourceExtractionMeta.mergePageMetadata(
                existingSource.extractionMeta,
                pageMetadata,
              ),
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
              extractionMeta: SourceExtractionMeta.empty
            .withPageMetadata(pageMetadata)
            .encode(),
            );
      final persistResult = existingSourceId != null || retriedSource != null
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
          pickedFilePath: pickedFilePath,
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
          extractionMeta: SourceExtractionMeta.fromMetaJson(
            extractionResult.toMetaJson(),
            pageMetadata: pageMetadata,
          ).encode(),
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

      // #2147: partial extraction failures (e.g. some ASR chunks failed but a
      // transcript was produced) are warnings, not errors: keep the text and
      // record the failed chunks on the persisted source instead of reporting
      // a clean success.
      final warningNotes = extractionResult.warnings;
      if (warningNotes.isNotEmpty) {
        _logger.w(
          'Extraction produced warnings for source ${source.id}: '
          '${warningNotes.join(' | ')}',
        );
      }
      final noteText = [
        if (truncationNote != null) truncationNote,
        ...warningNotes,
      ].join(' ');

      updated = updated.copyWith(
        extractedText: extractionResult.text,
        extractionMethod: extractionResult.extractionMethod,
        errorMessage: noteText.isNotEmpty
            ? (updated.errorMessage.isEmpty
                ? noteText
                : '${updated.errorMessage} $noteText')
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
            : SourceExtractionMeta.fromMetaJson(
                extractionResult.toMetaJson(),
                pageMetadata: pageMetadata,
              ).encode(),
      );
      final extractionSave = await _saveSource(updated);
      if (extractionSave.isFailure) {
        return Result.failure(extractionSave.error);
      }
      await _indexChunksBestEffort(updated);
      _logger.d('Stage 1 complete: text extracted (${extractionResult.text.length} chars) via ${extractionResult.extractionMethod}');

      _chunkedProcessor.reset();
      var studyChunks = chunks;
      // #3946: topics proposed from the content when the subject has none;
      // #3982: tracks a requested syllabus extraction that could not run.
      var effectiveTopics = possibleTopics;
      var suggestedTopics = const <String>[];
      // Per-chunk topic ids resolved from the chunked classification (#2232);
      // questions generated from a chunk inherit its topic instead of the
      // single source-level winner.
      var chunkTopicIds = <String>[];
      // #3502: a syllabus that yields several topics is not pinned to one
      // arbitrary topic. Questions are attributed per chunk when the chunks
      // were classified against those topics, and the stages that produce a
      // single artefact record the ambiguity instead of guessing.
      var multiTopicSyllabus = false;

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
        final proposed =
          suggestion.isSuccess ? suggestion.requireData() : const <String>[];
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
          chunkTopicIds = await _resolveChunkTopics(
            multi.chunkTopics,
            effectiveTopics,
            effectiveSubjectId,
          );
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
              ? _confidenceText(conf)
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
            chunkTopicIds = await _resolveChunkTopics(
              single.chunkTopics,
              effectiveTopics,
              effectiveSubjectId,
            );
            final fallbackId = await _resolveClassifiedTopic(
              single.topicId,
              effectiveTopics,
              effectiveSubjectId,
            );
            if (fallbackId.isNotEmpty) {
              matchedTopicIds = [fallbackId];
              matchedTopicConfidence = _confidenceText(single.confidence);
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
          chunkTopicIds = await _resolveChunkTopics(
            classificationResult.chunkTopics,
            effectiveTopics,
            effectiveSubjectId,
          );
          final matchedTopicId = await _resolveClassifiedTopic(
            classificationResult.topicId,
            effectiveTopics,
            effectiveSubjectId,
          );
          if (matchedTopicId.isNotEmpty) {
            matchedTopicIds = [matchedTopicId];
            matchedTopicConfidence =
                _confidenceText(classificationResult.confidence);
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
          final extractedTopics = topicsResult.data!;
          final extractedTopicIds = [
            for (final topic in extractedTopics) topic.id,
          ];
          // Persist every extracted topic id on the source: the single
          // `topicId` field cannot honestly represent a multi-topic
          // document (#3502).
          var next = _withExtractionMeta(
            updated,
            'syllabusTopicIds',
            extractedTopicIds,
          );
          // PR #141: also persist explicit topicIds/syllabusTopicIds fields
          // (master #3502 stores ids in extractionMeta; keep both in sync).
          next = next.copyWith(
            topicIds: extractedTopicIds,
            syllabusTopicIds: extractedTopicIds,
          );
          if (extractedTopics.length == 1) {
            next = next.copyWith(topicId: extractedTopics.single.id);
          } else {
            // Never attribute the whole document to the first topic the LLM
            // happened to list. Classify each chunk against the extracted
            // topics so generated questions keep a per-chunk topic when the
            // evidence exists, and record the remaining ambiguity.
            multiTopicSyllabus = true;
            final classified = await _classifyChunksAgainstSyllabusTopics(
              chunks,
              extractedTopics,
              classificationModelId,
              effectiveSubjectId,
            );
            if (runToken.isCancelled) {
              return await _cancelledRunResult(updated);
            }
            studyChunks = classified.studyChunks;
            chunkTopicIds = classified.chunkTopicIds;
            next = _withExtractionMeta(next, 'syllabusMultiTopic', true);
            final chunkTopicIdMap = <String, String>{
              for (
                var i = 0;
                i < studyChunks.length && i < chunkTopicIds.length;
                i++
              )
                if (chunkTopicIds[i].isNotEmpty)
                  '${studyChunks[i].chunkIndex}': chunkTopicIds[i],
            };
            if (chunkTopicIdMap.isNotEmpty) {
              next = _withExtractionMeta(
                next,
                'chunkTopicIds',
                chunkTopicIdMap,
              );
            }
          }
          final syllabusSave = await _saveSource(next);
          if (syllabusSave.isFailure) {
            return Result.failure(syllabusSave.error);
          }
          updated = next;
          _logger.d(
            'Stage 2 alternative: ${extractedTopics.length} topics extracted from syllabus',
          );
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
        final summaryResult =
            await _generateSummary(textToClassify, summarizationModelId);
        if (summaryResult.isFailure) {
          // #2530: count a failed summarize call into the same gate.
          _failedSingleCallCount++;
          _logger.w(
            'Failed to generate summary for source ${updated.id}: '
            '${summaryResult.error}',
          );
        } else {
          summary = summaryResult.data!;
        }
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
        _questionsSavedWithoutTopic = 0;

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
            chunkTopicIds: chunkTopicIds,
            sourceId: sourceId,
            studentId: studentId,
            generationModelId: generationModelId,
            validator: validator,
            allowedTypes: allowedQuestionTypes,
          );
        } else {
          final questionsResult = await _generateQuestions(
            textToClassify,
            effectiveSubjectId,
            updated.topicId,
            sourceId,
            studentId,
            generationModelId,
            validator: validator,
            allowedTypes: allowedQuestionTypes,
          );
          if (questionsResult.isFailure) {
            // #2530: a failed generation call must reach the gate too.
            _failedSingleCallCount++;
            _logger.w(
              'Question generation failed for source ${updated.id}: '
              '${questionsResult.error}',
            );
            questionIds = [];
          } else {
            questionIds = questionsResult.data!;
          }
        }

        // Cancelled during generation (#1770): check before the
        // save/stale-delete phase so a partial bank never replaces the
        // old one. Keep the existing bank linked and mark the source
        // failed instead of leaving it in a non-terminal status.
        if (runToken.isCancelled || _chunkedProcessor.isCancelled) {
          final cancelled = updated.copyWith(
            generatedQuestionIds: oldQuestionIds.isNotEmpty
                ? List<String>.from(oldQuestionIds)
                : updated.generatedQuestionIds,
          );
          _logger.w(
            'Pipeline cancelled while generating questions for source '
            '$sourceId; keeping ${oldQuestionIds.length} existing '
            'question(s), discarding ${questionIds.length} partial '
            'question(s)',
          );
          return await _cancelledRunResult(cancelled);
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
            // Keep validation scoped to this run while linking the full bank.
            generatedQuestionIds: keepOldQuestions
                ? {...questionIds, ...oldQuestionIds}.toList()
                : questionIds,
          );
          final questionsSave = await _saveSource(updated);
          if (questionsSave.isFailure) {
            // #2231: the questions are already in the bank with this source
            // id, but the source failed to record their ids. Roll them back
            // so the next run cannot regenerate and persist duplicates.
            await _rollbackGeneratedQuestions(questionIds, oldQuestionIds);
            return Result.failure(questionsSave.error);
          }

          // #3782: a question persisted with an empty topicId has no honest
          // topic mastery row (MasteryState is keyed by topic), so the count
          // must be visible on the source instead of only logged. Recorded
          // once the bank is linked - and before the stale-bank cleanup and
          // validation, whose failure paths must keep it - so cancellation
          // or a later failure keeps the marker on the saved source.
          if (_questionsSavedWithoutTopic > 0) {
            _logger.w(
              '$_questionsSavedWithoutTopic question(s) saved without topic '
              'attribution for source ${updated.id}',
            );
            final recorded = await _recordStageProblem(
              updated,
              'questionGenerationWithoutTopic',
              _questionsSavedWithoutTopic,
              _l10n.pipelineErrorQuestionGenerationWithoutTopic(
                _questionsSavedWithoutTopic,
              ),
            );
            if (recorded.isFailure) {
              return Result.failure(recorded.error);
            }
            updated = recorded.data!;
          }

          // Two-phase replacement (#338): the new bank is generated and
          // persisted BEFORE any stale question is removed, so a failed
          // regeneration can never empty the bank. Only delete stale ids
          // that were actually superseded by the new bank.
          final staleIds = keepOldQuestions ? const <String>[] : oldQuestionIds;
          for (final oldId in staleIds) {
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
        } else if (oldQuestionIds.isEmpty) {
          // #4199/#1989: a first run that was asked for questions and got
          // none is a failed, retryable run - never a silent completion.
          final failedChunks =
              _chunkedProcessor.failedChunkCount + _failedSingleCallCount;
          final failureMessage = failedChunks > 0
              ? '$failedChunks chunk(s) failed during LLM processing after '
                  'retries; no questions were generated.'
              : _l10n.pipelineErrorNoQuestionsGenerated;
          var failed = updated.copyWith(
            errorMessage: failureMessage,
            processingStatus: ProcessingStatus.failed.name,
          );
          if (failedChunks > 0) {
            failed = _withExtractionMeta(
                failed, 'failedChunkCount', failedChunks);
          }
          final failedSave = await _saveSource(failed);
          if (failedSave.isFailure) {
            return Result.failure(failedSave.error);
          }
          _logger.w(
            'No usable questions were generated for source ${updated.id}',
          );
          return Result.failure(failureMessage);
        } else {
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
            // be traced, refreshed and cleaned up. Earlier links are kept
            // while their rows exist, or deletion would miss them (#4110).
            updated = updated.copyWith(
              generatedLessonIds: <String>{
                ...updated.generatedLessonIds,
                lessonResult.data!.id,
              }.toList(),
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
          final reason = _stageSkipReason(
            updated,
            multiTopicSyllabus: multiTopicSyllabus,
          );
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
            // #4110: chapters and contents page are linked like the lesson.
            updated = updated.copyWith(
              generatedLessonIds: <String>{
                ...updated.generatedLessonIds,
                for (final lesson in slideDeckResult.data!) lesson.id,
              }.toList(),
            );
            final deckSave = await _saveSource(updated);
            if (deckSave.isFailure) {
              return Result.failure(deckSave.error);
            }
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
          final reason = _stageSkipReason(
            updated,
            multiTopicSyllabus: multiTopicSyllabus,
          );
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
          final reason = _stageSkipReason(
            updated,
            multiTopicSyllabus: multiTopicSyllabus,
          );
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
      // #2530: single-chunk helper failures are part of the same count, so
      // a total outage on one chunk can no longer complete as success.
      final failedChunks =
          _chunkedProcessor.failedChunkCount + _failedSingleCallCount;
      if (failedChunks > 0) {
        final failedMeta = SourceExtractionMeta.decode(
          updated.extractionMeta,
          sourceId: updated.id,
        ).withExtractionEntry('failedChunkCount', failedChunks);
        final nothingProduced = updated.topicId.isEmpty &&
            updated.summary.isEmpty &&
            updated.generatedQuestionIds.isEmpty;
        if (nothingProduced) {
          final failureMessage =
              '$failedChunks chunk(s) failed during LLM processing after '
              'retries; no topic, summary or questions were generated.';
          updated = updated.copyWith(
            extractionMeta: failedMeta.encode(),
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
          extractionMeta: failedMeta.encode(),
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
    bool keepOldQuestions = false,
  }) async {
    final hasExtractedText = source.extractedText.isNotEmpty;
    final textToProcess =
        hasExtractedText ? source.extractedText : source.content;
    if (textToProcess.isEmpty) {
      return Result.failure('Source has no content to reprocess');
    }
    final oldIds = oldQuestionIds ?? List<String>.from(source.generatedQuestionIds);
    final appOwnedPath =
        hasExtractedText ? null : await _appOwnedPath(textToProcess);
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
      keepOldQuestions: keepOldQuestions,
      pickedFilePath: appOwnedPath,
    );
  }

  /// The path behind [content] when it is the copy this app made of a picked
  /// file (#2471), so a source saved without processing can be processed
  /// later. Every other `file://` string stays untrusted (#3496).
  Future<String?> _appOwnedPath(String content) async {
    if (kIsWeb || !content.startsWith('file://')) return null;
    final path = content.substring('file://'.length);
    try {
      final directory = await _sourceFilesDirectory();
      return p.isWithin(directory.path, path) ? path : null;
    } catch (e) {
      _logger.w('Failed to resolve the app-owned sources directory', e);
      return null;
    }
  }

  /// Validating stage (#2746): re-reads every persisted question and keeps
  /// it `pending` when it passes the shared [QuestionValidator], or moves it
  /// to `needsReview` (with reasons) when it does not. Passing structure
  /// never approves a question (#3309) - the answer key is still unverified.
  /// Already-approved (human-reviewed) questions are left alone. Questions
  /// that cannot be re-read stay pending and are reported as warnings rather
  /// than silently approved.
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

      // Never downgrade a human-approved question: the structural pass has
      // no authority over an already-reviewed key (#3309).
      final isHumanApproved =
          question.validationStatus == ValidationStatus.approved;
      var saved = true;
      if (!isHumanApproved && question.validationStatus != targetStatus) {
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

  /// Fetches and cleans [url]. The full [ScrapedPage] is returned (not just
  /// its text) so the caller can use the page title, provenance and
  /// canonical URL instead of dropping the extracted metadata (#2483).
  Future<Result<ScrapedPage>> fetchAndScrapeUrl(String url) async {
    return _webScraper.fetchPageContent(url);
  }

  /// Key under which a scraped page's metadata is stored in a Source's
  /// `extractionMeta` JSON (#2483). Owned by [SourceExtractionMeta].
  static const String pageMetadataKey = SourceExtractionMeta.pageMetadataKey;

  /// Finds an existing source of [studentId] that already represents
  /// [canonicalUrl], either as its submitted URL or as scraped metadata.
  /// Canonical URLs collapse tracking-parameter/redirect variants, so this
  /// catches duplicates the content hash cannot (#2483).
  ///
  /// The student scope matters: every student shares one Hive box, so an
  /// unscoped match rejected student B's upload as a duplicate of student
  /// A's source and leaked A's title in the error. Only a completed source
  /// blocks the upload (#343): a failed or pending attempt is retryable and
  /// must not permanently lock the page out.
  ///
  /// A failed source listing is surfaced as a failure instead of being read
  /// as "no duplicate": the old `?? const <Source>[]` silently hid it.
  Future<Result<Source?>> _findDuplicateByCanonicalUrl(
    String? canonicalUrl, {
    required String studentId,
  }) async {
    final target = _normalizeUrlForDuplicateCheck(canonicalUrl);
    if (target == null) return Result.success(null);
    final studentResult = await _sourceRepository.getByStudent(studentId);
    if (studentResult.isFailure) {
      _logger.w(
        'Failed to list sources for canonical URL duplicate check',
        studentResult.error,
      );
      return Result.failure(studentResult.error);
    }
    final sources = studentResult.data;
    if (sources == null) {
      _logger.w(
        'Source listing succeeded without data; skipping canonical URL '
        'duplicate check',
      );
      return Result.success(null);
    }
    for (final source in sources) {
      if (source.processingStatus != ProcessingStatus.completed.name) {
        continue;
      }
      if (_normalizeUrlForDuplicateCheck(source.sourceUrl) == target) {
        return Result.success(source);
      }
      final metaUrl = SourceExtractionMeta.decode(
        source.extractionMeta,
        sourceId: source.id,
      ).pageMetadata?.canonicalUrl;
      if (_normalizeUrlForDuplicateCheck(metaUrl) == target) {
        return Result.success(source);
      }
    }
    return Result.success(null);
  }

  /// Lower-cases scheme and host, drops the fragment and a trailing slash so
  /// the same page compares equal across its common URL spellings.
  static String? _normalizeUrlForDuplicateCheck(String? url) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return trimmed.toLowerCase();
    final path = uri.path.length > 1 && uri.path.endsWith('/')
        ? uri.path.substring(0, uri.path.length - 1)
        : uri.path;
    return uri
        .replace(
          scheme: uri.scheme.toLowerCase(),
          host: uri.host.toLowerCase(),
          path: path,
          fragment: '',
        )
        .toString();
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
    final meta = SourceExtractionMeta.decode(
      source.extractionMeta,
      sourceId: source.id,
    ).withExtractionEntry(key, value);
    return source.copyWith(extractionMeta: meta.encode());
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

  /// Best-effort rollback of questions persisted by the current run when the
  /// source save that records their ids fails (#2231). Ids that were already
  /// part of the previous bank are kept so the old bank survives untouched.
  /// Failures are logged: the original save error is what the caller reports.
  Future<void> _rollbackGeneratedQuestions(
    List<String> createdIds,
    List<String> previousIds,
  ) async {
    for (final id in createdIds) {
      if (previousIds.contains(id)) continue;
      final deleteResult = await _questionRepository.delete(id);
      if (deleteResult.isFailure) {
        _logger.w(
          'Failed to roll back unlinked question $id after source save failure',
          deleteResult.error,
        );
      }
    }
  }

  /// Chunked-at-ingest embedding: embeds [source]'s chunks and persists the
  /// vectors. Best-effort — a missing index or embed failure only logs (never
  /// fails ingestion) so substring search still works as the fallback.
  Future<void> _indexChunksBestEffort(Source source) async {
    final index = _semanticIndex ?? _sourceRepository.semanticIndex;
    if (index == null) return;
    try {
      final result = await index.indexSourceChunks(source);
      if (result.isFailure) {
        _logger.w(
          'Chunk embedding index skipped for source ${source.id}',
          result.error,
        );
      }
    } catch (e) {
      _logger.w(
        'Chunk embedding index failed for source ${source.id}',
        e,
      );
    }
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
    // #3371: the cancel may have been caused by deleting this very source.
    // Persisting a terminal status for a row that is gone would re-create it,
    // so only save when the source still exists (an unreadable row keeps the
    // previous best-effort behaviour).
    final existing = await _sourceRepository.get(source.id);
    if (existing.isSuccess && existing.data == null) {
      _logger.d(
        'Pipeline cancelled for deleted source ${source.id}; '
        'not re-creating it',
      );
      return Result.failure(message);
    }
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
      if (topicsResult.isFailure) {
        _logger.w(
          'Failed to read topics while resolving "$topicTitle"; '
          'matching against none',
          topicsResult.error,
        );
      }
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

  /// Resolves the per-chunk classification answers to topic ids (#2232).
  /// Repeated titles are resolved once so a multi-chunk document does not
  /// re-create or re-query the same topic per chunk. Unclassified chunks stay
  /// empty so the caller falls back to the source-level topic.
  Future<List<String>> _resolveChunkTopics(
    List<String> chunkTopics,
    List<String> possibleTopics,
    String subjectId,
  ) async {
    if (chunkTopics.isEmpty) return const [];
    final resolvedByTitle = <String, String>{};
    final resolved = <String>[];
    for (final title in chunkTopics) {
      if (title.isEmpty) {
        resolved.add('');
        continue;
      }
      final cached = resolvedByTitle[title];
      if (cached != null) {
        resolved.add(cached);
        continue;
      }
      final topicId = await _resolveClassifiedTopic(
        title,
        possibleTopics,
        subjectId,
      );
      resolvedByTitle[title] = topicId;
      resolved.add(topicId);
    }
    return resolved;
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
    return result.data!;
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

  /// Auto-detects the subject for [text] with one structured model choice over
  /// the known subjects (the model picks a candidate key; prose is never
  /// scraped for a subject name, and a name appearing in the text is not a
  /// verdict, #3589). Returns a [Result] with the subject id or a failure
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
      final modelId = classificationModelId ?? '';
      if (modelId.isEmpty) {
        return Result.failure('No model configured for subject auto-detect');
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
        untrustedContentBlock('source material', excerpt),
      );
      final chatResult = await _llmService.chat(
        message: prompt,
        modelId: modelId,
        systemPrompt: withUntrustedContentDirective(l10n.classifySystemPrompt),
        feature: _feature,
        taskType: _feature,
      );
      if (chatResult.isFailure) {
        _logger.w('Subject auto-detect model call failed', chatResult.error);
        return Result.failure(chatResult.error ?? 'Subject auto-detect failed');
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
      return result.data!;
    } catch (e) {
      _logger.w('Failed to load subjects for auto-detect', e);
      return const [];
    }
  }

  Future<List<String>> _generateQuestionsChunked({
    required List<SourceChunk> chunks,
    required String subjectId,
    required String topicId,
    List<String> chunkTopicIds = const [],
    required String sourceId,
    required String studentId,
    required String generationModelId,
    QuestionDataValidator? validator,
    List<String> allowedTypes = _defaultAllowedTypes,
  }) async {
    final questionIds = <String>[];
    // Map each chunk's own index to the topic id resolved for it, so a mixed
    // document's questions are tagged with their chunk's topic and only fall
    // back to the source-level topic when the chunk had none (#2232).
    final chunkTopicById = <int, String>{
      for (var i = 0; i < chunks.length && i < chunkTopicIds.length; i++)
        if (chunkTopicIds[i].isNotEmpty) chunks[i].chunkIndex: chunkTopicIds[i],
    };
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
        try {
          final generated = GeneratedQuestion.fromLlm(
            chunkResult.questionData,
            validator: _questionValidator,
            allowedTypes: allowedTypes,
            extraValidator: validator,
            context: 'chunk ${chunkResult.chunkIndex} question',
          );
          if (generated.isFailure) {
            _logger.w('Skipping malformed question: ${generated.error}');
            continue;
          }
          final generatedQuestion = generated.data!;
          final normalizedText = generatedQuestion.text.normalized;
          if (seenTexts.contains(normalizedText)) {
            _logger.d('Skipping duplicate question: ${generatedQuestion.text}');
            continue;
          }

          final qId = IdGenerator.generate('q');
          final questionTopicId =
              chunkTopicById[chunkResult.chunkIndex] ?? topicId;

          final question = generatedQuestion.toQuestion(
            id: qId,
            subjectId: subjectId,
            topicId: questionTopicId,
            sourceId: sourceId,
            // Truthful provenance so the Question Bank can distinguish
            // AI-generated content from student-authored questions
            // (agent_must_read.md §9; vision_next_term.md §4.3).
            model: generationModelId.isEmpty ? null : generationModelId,
            tags: ['chunk_${chunkResult.chunkIndex}'],
          );
          final result = await _questionRepository.create(question);
          if (result.isSuccess) {
            // #1903: only a persisted question occupies the seen slot.
            seenTexts.add(normalizedText);
            questionIds.add(qId);
            if (question.topicId.isEmpty) _questionsSavedWithoutTopic++;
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
      // #2156: never re-run generation over the whole document once
      // questions from earlier chunks are already persisted - that
      // duplicates the bank and burns another full LLM call.
      if (questionIds.isNotEmpty) {
        _logger.w(
          'Chunked question generation failed; not falling back: '
          '${questionIds.length} question(s) are already persisted',
          e,
        );
        return questionIds;
      }
      _logger.w('Chunked question generation failed, falling back to per-chunk calls', e);
      // Merge instead of replace (#936): ids already persisted stay linked
      // to the source, and [seenTexts] stops the fallback recreating them.
      // One call per chunk, so no prompt outgrows the model's context.
      for (final chunk in chunks) {
        final fallback = await _generateQuestions(
          chunk.text,
          subjectId,
          topicId,
          sourceId,
          studentId,
          generationModelId,
          validator: validator,
          allowedTypes: allowedTypes,
          seenNormalizedTexts: seenTexts,
        );
        if (fallback.isFailure) {
          // #2530: each fallback call's failure must reach the gate.
          _failedSingleCallCount++;
          _logger.w(
            'Fallback question generation failed for source $sourceId: '
            '${fallback.error}',
          );
        } else {
          questionIds.addAll(fallback.data!);
        }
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
          '\n\nContent:\n${untrustedContentBlock('source material', content)}';

      final result = await _llmService.chat(
        message: prompt,
        modelId: classificationModelId,
        systemPrompt: withUntrustedContentDirective(
          'You are a curriculum organizer. Reply with only a JSON '
          'array of topic-name strings; any other output shape is rejected.',
        ),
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

  Future<Result<List<({String id, String title})>>> _extractTopicsFromSyllabus(
    String content,
    String subjectId,
    String classificationModelId,
  ) async {
    try {
      // #4231: one bounded prompt per window, so a long syllabus fits small
      // models. Every reply is parsed before anything is written.
      final topicNames = <String>[];
      for (final window in _chunkedProcessor.splitIntoChunks(content)) {
        if (_activeRunToken?.isCancelled ?? false) {
          return Result.failure('Topic extraction cancelled');
        }
        final prompt = 'Extract a list of topic names from the following syllabus content. '
            'Reply with a JSON array of strings only, e.g. ["Algebra", "Geometry"]. '
            'No prose, no markdown, no numbering and no trailing commas.'
            '\n\nContent:\n${untrustedContentBlock('syllabus', window.text)}';

        final result = await _llmService.chat(
          message: prompt,
          modelId: classificationModelId,
          systemPrompt: withUntrustedContentDirective(
            'You are a syllabus parser. Reply with only a JSON array of '
            'topic-name strings; any other output shape is rejected.',
          ),
          feature: _feature,
          taskType: _feature,
        );
        if (result.isFailure) {
          _logger.w('Syllabus topic extraction LLM call failed', result.error);
          return Result.failure(result.error ?? 'Topic extraction failed');
        }

        final parsed = _parseTopicList(result.data!.trim());
        if (parsed.isFailure) {
          return Result.failure(parsed.error ?? 'Topic extraction failed');
        }
        topicNames.addAll(parsed.data!);
      }

      if (topicNames.isEmpty) {
        return Result.success(const <({String id, String title})>[]);
      }

      // Dedupe within the extracted list first so the same syllabus name
      // stated twice does not create two topics (#340).
      final seenNames = <String>{};
      final uniqueNames = <String>[];
      for (final name in topicNames) {
        if (seenNames.add(name.normalized)) uniqueNames.add(name);
      }

      final createdTopics = <({String id, String title})>[];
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
        // #1639: without the existing list every topic would be re-created.
        return Result.failure(
          'Topic repository unavailable for syllabus dedupe: ${existingResult.error}',
        );
      }
      final existingTopics = existingResult.data!;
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
          createdTopics.add((id: existingMatch.id, title: existingMatch.title));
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
        createdTopics.add((id: topic.id, title: topic.title));
        _logger.i('Auto-created syllabus topic "$name" under subject $subjectId');
      }

      // #3714: names were listed but none persisted. Report a failure so the
      // caller records the stage problem instead of a clean empty success;
      // partial success keeps returning the topics that did survive.
      if (createdTopics.isEmpty && uniqueNames.isNotEmpty) {
        _logger.w(
          'No syllabus topics could be persisted for subject $subjectId '
          '(${uniqueNames.length} listed)',
        );
        return Result.failure(
          firstPersistenceError ?? 'No syllabus topics could be persisted',
        );
      }

      return Result.success(createdTopics);
    } catch (e) {
      _logger.w('Failed to extract topics from syllabus', e);
      return Result.failure(e.toString());
    }
  }

  /// Classifies [chunks] against the topics extracted from a syllabus and
  /// resolves each chunk's canonical answer title back to a topic id (#3502).
  ///
  /// The returned topic ids are positional over the returned study chunks
  /// (master's `ClassificationResult.chunkTopics` contract, #2232); a chunk
  /// without a valid answer resolves to an empty id so generated material
  /// from it keeps an empty topic instead of an arbitrary one.
  Future<({List<SourceChunk> studyChunks, List<String> chunkTopicIds})>
  _classifyChunksAgainstSyllabusTopics(
    List<SourceChunk> chunks,
    List<({String id, String title})> topics,
    String classificationModelId,
    String subjectId,
  ) async {
    if (chunks.isEmpty || topics.isEmpty) {
      return (studyChunks: chunks, chunkTopicIds: const <String>[]);
    }
    final idByTitle = {
      for (final topic in topics) topic.title.normalized: topic.id,
    };
    final classification = await _chunkedProcessor.classifyChunks(
      chunks: chunks,
      possibleTopics: [for (final topic in topics) topic.title],
      modelId: classificationModelId,
      subjectId: subjectId,
    );
    return (
      studyChunks: classification.studyChunks ?? chunks,
      chunkTopicIds: [
        for (final title in classification.chunkTopics)
          title.isEmpty ? '' : (idByTitle[title.normalized] ?? ''),
      ],
    );
  }

  /// Why an optional generation stage cannot run for [source]: no topic at
  /// all, a multi-topic document that was deliberately left unattributed
  /// (#3502), or a missing generator.
  String _stageSkipReason(
    Source source, {
    required bool multiTopicSyllabus,
  }) {
    if (source.topicId.isNotEmpty) return 'generatorUnavailable';
    return multiTopicSyllabus ? 'multiTopicSource' : 'noTopic';
  }

  /// Generates a summary of [content]. Returns a failed [Result] when the
  /// LLM call fails or throws (#2530) so the caller can feed it into the
  /// completion gate.
  Future<Result<String>> _generateSummary(
    String content,
    String summarizationModelId,
  ) async {
    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.summarizeUserPrompt(
        untrustedContentBlock('source material', content),
      );

      final result = await _llmService.chat(
        message: prompt,
        modelId: summarizationModelId,
        systemPrompt: withUntrustedContentDirective(l10n.summarizeSystemPrompt),
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) {
        return Result.failure(result.error ?? 'Summary LLM call failed');
      }
      final response = result.data!;

      return Result.success(response.trim());
    } catch (e) {
      _logger.w('Summary generation failed', e);
      return Result.failure(e.toString());
    }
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

  /// Decodes the LLM question response through the shared [LlmJson] codec
  /// (#2156): markdown fences/prose are tolerated, non-map array elements are
  /// skipped individually, and a wrongly shaped container yields no items
  /// instead of throwing.
  List<Map<String, dynamic>> _parseQuestionResponse(String response) {
    final items = LlmJson.decodeItems(
      response,
      itemsKey: 'questions',
      context: 'Question generation',
    );
    if (items.isFailure) {
      _logger.w('Failed to parse question response: ${items.error}');
      return [];
    }
    final mapped = LlmJson.mapItems<Map<String, dynamic>>(
      items.data!,
      context: 'Question generation',
      parse: (item) => item is Map<String, dynamic> ? item : null,
    );
    if (mapped.isFailure) {
      _logger.w('No usable question items: ${mapped.error}');
      return [];
    }
    return mapped.data!;
  }

  /// Generates and persists questions for [content]. Returns a failed
  /// [Result] when the LLM call fails or throws (#2530) so the caller can
  /// feed it into the completion gate; a successful `Result` carries the
  /// persisted question ids (persist failures are surfaced separately via
  /// [_failedQuestionSaveCount]).
  Future<Result<List<String>>> _generateQuestions(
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
      final prompt = l10n.generateQuestionUserPrompt(
        untrustedContentBlock('source material', content),
      );

      final result = await _llmService.chat(
        message: prompt,
        modelId: generationModelId,
        systemPrompt:
            withUntrustedContentDirective(l10n.generateQuestionSystemPrompt),
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) {
        return Result.failure(
          result.error ?? 'Question generation LLM call failed',
        );
      }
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
        final generated = GeneratedQuestion.fromLlm(
          qData,
          validator: _questionValidator,
          allowedTypes: allowedTypes,
          extraValidator: validator,
          context: 'generated question',
        );
        if (generated.isFailure) {
          _logger.w('Skipping malformed question: ${generated.error}');
          continue;
        }
        final generatedQuestion = generated.data!;
        final normalizedText = generatedQuestion.text.normalized;
        if (seenTexts.contains(normalizedText)) {
          _logger.d('Skipping duplicate question: ${generatedQuestion.text}');
          continue;
        }
        final qId = IdGenerator.generate('q');
        final question = generatedQuestion.toQuestion(
          id: qId,
          subjectId: subjectId,
          topicId: topicId,
          sourceId: sourceId,
          // Truthful provenance so the Question Bank can distinguish
          // AI-generated content from student-authored questions
          // (agent_must_read.md §9; vision_next_term.md §4.3).
          model: generationModelId.isEmpty ? null : generationModelId,
        );
        final result = await _questionRepository.create(question);
        if (result.isSuccess) {
          seenTexts.add(normalizedText);
          questionIds.add(qId);
          if (question.topicId.isEmpty) _questionsSavedWithoutTopic++;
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
      // Preserve ids persisted before the failure (master behaviour);
      // only a failure with nothing persisted reaches the gate as failed.
      if (questionIds.isEmpty) return Result.failure(e.toString());
    }
    return Result.success(questionIds);
  }

  static const List<String> _defaultAllowedTypes =
      QuestionValidator.defaultAllowedTypes;

  void dispose() {
    _webScraper.dispose();
    _documentExtractor.dispose();
  }
}
