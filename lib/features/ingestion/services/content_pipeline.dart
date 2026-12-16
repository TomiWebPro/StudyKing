import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;

import 'package:flutter/material.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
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
  final List<String> warnings;

  const _QuestionValidationOutcome({
    required this.validatedCount,
    required this.needsReviewCount,
    required this.warnings,
  });

  /// True only when at least one persisted question was re-read and every
  /// re-read question was rejected — unreadable questions stay pending and
  /// do not count either way.
  bool get allRejected => needsReviewCount > 0 && validatedCount == 0;
}

class ContentPipeline {
  final LlmService _llmService;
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
            ChunkedContentProcessor(llmService: llmService, localeName: localeName, feature: feature),
        _subjectRepository = subjectRepository ?? SubjectRepository(),
        _questionValidator = questionValidator ?? const QuestionValidator(),
        _localeName = localeName,
        _feature = feature;

  bool _cancelled = false;

  /// Generated questions whose repository create failed during the current
  /// run (#826). Reset at the start of each question-generation stage and
  /// surfaced on the source instead of silently dropping the questions.
  int _failedQuestionSaveCount = 0;

  void cancel() {
    _cancelled = true;
    _chunkedProcessor.cancel();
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
  }) async {
    try {
      final contentHash = _computeContentHash(content);
      final duplicate = await _findDuplicateByHash(contentHash) ??
          await _findDuplicateByCanonicalUrl(pageMetadata?.canonicalUrl);
      if (duplicate != null) {
        return Result.failure(
          'DUPLICATE:${duplicate.id}:${duplicate.title}',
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
        extractionMeta: _pageMetadataJson(pageMetadata) ?? '',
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

  String _computeContentHash(String content) {
    final bytes = utf8.encode(content);
    return sha256.convert(bytes).toString();
  }

  Future<Source?> _findDuplicateByHash(String hash) async {
    try {
      final allResult = await _sourceRepository.getAll();
      final all = allResult.data ?? [];
      for (final s in all) {
        if (s.contentHash == hash) return s;
      }
    } catch (e) {
      _logger.w('Failed to check duplicates', e);
    }
    return null;
  }

  String userFriendlyError(dynamic error) {
    final l10n = _l10n;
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
    if (msg.contains('TimeoutException') || msg.contains('timed out')) {
      return l10n.pipelineErrorTimeout;
    }
    if (msg.contains('429') || msg.contains('rate limit') || msg.contains('Too many requests')) {
      return l10n.pipelineErrorRateLimited;
    }
    if (msg.contains('401') || msg.contains('API key') || msg.contains('auth')) {
      return l10n.pipelineErrorInvalidApiKey;
    }
    if (msg.contains('404') || msg.contains('not found') || msg.contains('Model not found')) {
      return l10n.pipelineErrorModelNotFound;
    }
    if (msg.contains('FormatException') || msg.contains('JSON') || msg.contains('parse')) {
      return l10n.pipelineErrorMalformedResponse;
    }
    if (msg.contains('pdf') || msg.contains('Could not read')) {
      return l10n.pipelineErrorUnreadableFile;
    }
    return msg;
  }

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
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = _defaultAllowedTypes,
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
  }) async {
    _cancelled = false;
    final sourceId = existingSourceId ?? IdGenerator.generate('src');
    Source source;
    try {
      final contentHash = _computeContentHash(content);
      if (existingSourceId == null) {
        final duplicate = await _findDuplicateByHash(contentHash) ??
            await _findDuplicateByCanonicalUrl(pageMetadata?.canonicalUrl);
        if (duplicate != null && duplicate.id != sourceId) {
          return Result.failure(
            'DUPLICATE:${duplicate.id}:${duplicate.title}',
          );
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
              content: content,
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
              contentHash: contentHash,
              extractionMeta: _mergePageMetadataJson(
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
              syllabusId: syllabusId,
              sourceUrl: sourceUrl,
              studentId: studentId,
              language: language,
              processingStatus: ProcessingStatus.pending.name,
              createdAt: DateTime.now(),
              contentHash: contentHash,
              extractionMeta: _pageMetadataJson(pageMetadata) ?? '',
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
      if (_cancelled) return Result.failure('Pipeline cancelled');
      onProgress?.call(ProcessingStatus.extracting, _l10n.pipelineStageExtracting);
      updated = _updateStatus(updated, ProcessingStatus.extracting);
      final extractionResult = await _documentExtractor.extractText(
        rawContent: content,
        sourceType: type,
        sourceUrl: sourceUrl,
      );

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
          extractedText: '',
          chunks: '',
          // #1898: a failed reprocess must not wipe figures from the
          // stored source; they are only replaced when a run regenerates
          // them (fresh sources have '' here anyway).
          figuresJson: updated.figuresJson,
          extractionMeta: jsonEncode(_mergePageMetadataMap(
            extractionResult.toMetaJson(),
            pageMetadata,
          )),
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
        return Result.failure(
          userFriendlyError(extractionResult.errorMessage ?? 'Extraction failed'),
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
        extractionMeta: jsonEncode(_mergePageMetadataMap(
          extractionResult.toMetaJson(),
          pageMetadata,
        )),
      );
      final extractionSave = await _saveSource(updated);
      if (extractionSave.isFailure) {
        return Result.failure(extractionSave.error);
      }
      _logger.d('Stage 1 complete: text extracted (${extractionResult.text.length} chars) via ${extractionResult.extractionMethod}');

      _chunkedProcessor.reset();

      if (_cancelled) return Result.failure('Pipeline cancelled');
      if (possibleTopics.isNotEmpty) {
        onProgress?.call(ProcessingStatus.classifying, _l10n.pipelineStageClassifyingTopic);
        updated = _updateStatus(updated, ProcessingStatus.classifying);

        String matchedTopicId;
        String matchedTopicConfidence;
        if (chunks.length > 1) {
          final classificationResult = await _chunkedProcessor.classifyChunks(
            chunks: chunks,
            possibleTopics: possibleTopics,
            modelId: classificationModelId,
            subjectId: subjectId,
          );
          matchedTopicId = await _resolveClassifiedTopic(
            classificationResult.topicId,
            possibleTopics,
            subjectId,
          );
          matchedTopicConfidence = classificationResult.confidence.toStringAsFixed(2);
          _logger.d('Chunked classification: topic="${classificationResult.topicId}" confidence=${classificationResult.confidence.toStringAsFixed(2)}');
        } else {
          matchedTopicId = await _classifyTopic(
            textToClassify,
            possibleTopics,
            classificationModelId,
            subjectId,
          );
          matchedTopicConfidence = '';
        }

        if (matchedTopicId.isNotEmpty) {
          updated = updated.copyWith(
            topicId: matchedTopicId,
            topicConfidence: matchedTopicConfidence,
          );
          final topicSave = await _saveSource(updated);
          if (topicSave.isFailure) {
            return Result.failure(topicSave.error);
          }
        }
        _logger.d('Stage 2 complete: topic classified');
      } else if (subjectId.isNotEmpty && type == SourceType.syllabus) {
        onProgress?.call(ProcessingStatus.classifying, _l10n.pipelineStageExtractingSyllabusTopics);
        updated = _updateStatus(updated, ProcessingStatus.classifying);
        final extractedTopicIds = await _extractTopicsFromSyllabus(
          textToClassify,
          subjectId,
          classificationModelId,
        );
        if (extractedTopicIds.isNotEmpty) {
          updated = updated.copyWith(topicId: extractedTopicIds.first);
          final syllabusSave = await _saveSource(updated);
          if (syllabusSave.isFailure) {
            return Result.failure(syllabusSave.error);
          }
          _logger.d('Stage 2 alternative: ${extractedTopicIds.length} topics extracted from syllabus');
        }
      }

      if (_cancelled) return Result.failure('Pipeline cancelled');
      onProgress?.call(ProcessingStatus.summarizing, _l10n.pipelineStageSummarizing);
      updated = _updateStatus(updated, ProcessingStatus.summarizing);

      String summary = '';
      if (chunks.length > 1) {
        final summaryResult = await _chunkedProcessor.generateConsolidatedSummary(
          chunks: chunks,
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

      if (_cancelled) return Result.failure('Pipeline cancelled');
      if (generateQuestions) {
        onProgress?.call(ProcessingStatus.generatingQuestions, _l10n.pipelineStageGeneratingQuestions);
        updated = _updateStatus(updated, ProcessingStatus.generatingQuestions);
        _failedQuestionSaveCount = 0;

        List<String> questionIds;
        if (chunks.length > 1) {
          questionIds = await _generateQuestionsChunked(
            chunks: chunks,
            subjectId: subjectId,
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
            subjectId,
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

        if (_cancelled) return Result.failure('Pipeline cancelled');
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
        updated = _updateStatus(updated, ProcessingStatus.completed);

        if (updated.topicId.isEmpty && questionIds.isNotEmpty) {
          _logger.w('Questions generated with empty topicId for source ${updated.id}');
        }
      }

      if (_cancelled) return Result.failure('Pipeline cancelled');
      if (generateLessons) {
        if (_lessonAgentService != null && updated.topicId.isNotEmpty) {
          onProgress?.call(ProcessingStatus.generatingQuestions, _l10n.pipelineStageGeneratingLesson);
          final textForLesson = updated.extractedText.isNotEmpty ? updated.extractedText : content;
          final lessonResult = await _lessonAgentService.generateLessonFromSource(
            subjectId: updated.subjectId.isNotEmpty ? updated.subjectId : subjectId,
            topicId: updated.topicId,
            topicTitle: title,
            sourceContent: textForLesson,
            localeName: _localeName,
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

      if (_cancelled) return Result.failure('Pipeline cancelled');
      if (generateSlideDecks) {
        if (_slideDeckGenerator != null && updated.topicId.isNotEmpty) {
          onProgress?.call(ProcessingStatus.generatingQuestions, _l10n.pipelineStageGeneratingSlideDeck);
          final textForSlideDeck = updated.extractedText.isNotEmpty ? updated.extractedText : content;
          final slideDeckResult = await _slideDeckGenerator.generateSlideDeck(
            subjectId: updated.subjectId.isNotEmpty ? updated.subjectId : subjectId,
            topicId: updated.topicId,
            topicTitle: title,
            sourceContent: textForSlideDeck,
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

      if (_cancelled) return Result.failure('Pipeline cancelled');
      if (generateFlashcards) {
        if (_flashcardGenerator != null && updated.topicId.isNotEmpty) {
          onProgress?.call(ProcessingStatus.generatingFlashcards, _l10n.pipelineStageGeneratingFlashcards);
          updated = _updateStatus(updated, ProcessingStatus.generatingFlashcards);
          final textForFlashcards = updated.extractedText.isNotEmpty ? updated.extractedText : content;
          final flashcardResult = await _flashcardGenerator.generateFlashcards(
            content: textForFlashcards,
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

      if (_cancelled) return Result.failure('Pipeline cancelled');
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
        return Result.failure(userMsg);
      } catch (e2) {
        _logger.w('Failed to save failed source', e2);
        return Result.failure(userMsg);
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
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = _defaultAllowedTypes,
    ProcessingProgressCallback? onProgress,
    List<String>? oldQuestionIds,
  }) async {
    final textToProcess = source.extractedText.isNotEmpty ? source.extractedText : source.content;
    if (textToProcess.isEmpty) {
      return Result.failure('Source has no content to reprocess');
    }
    final oldIds = oldQuestionIds ?? List<String>.from(source.generatedQuestionIds);
    return processFullPipeline(
      title: source.title,
      content: textToProcess,
      type: source.type,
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

      if (question.validationStatus != targetStatus) {
        final updateResult = await _questionRepository.setValidationStatus(
          questionId,
          targetStatus,
        );
        if (updateResult.isFailure) {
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
        validatedCount++;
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
  /// `extractionMeta` JSON (#2483).
  static const String pageMetadataKey = 'pageMetadata';

  static Map<String, dynamic> _mergePageMetadataMap(
    Map<String, dynamic> meta,
    PageMetadata? pageMetadata,
  ) {
    if (pageMetadata == null || pageMetadata.isEmpty) return meta;
    return {...meta, pageMetadataKey: pageMetadata.toMap()};
  }

  /// Merges scraped [pageMetadata] into an existing `extractionMeta` JSON
  /// string. Returns it unchanged when there is nothing to persist.
  static String _mergePageMetadataJson(
    String existingJson,
    PageMetadata? pageMetadata,
  ) {
    if (pageMetadata == null || pageMetadata.isEmpty) return existingJson;
    Map<String, dynamic> meta = <String, dynamic>{};
    if (existingJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(existingJson);
        if (decoded is Map<String, dynamic>) {
          meta = Map<String, dynamic>.from(decoded);
        }
      } catch (e) {
        _logger.w('Failed to decode existing extractionMeta', e);
      }
    }
    return jsonEncode(_mergePageMetadataMap(meta, pageMetadata));
  }

  static String? _pageMetadataJson(PageMetadata? pageMetadata) {
    if (pageMetadata == null || pageMetadata.isEmpty) return null;
    return jsonEncode({pageMetadataKey: pageMetadata.toMap()});
  }

  /// Finds an existing source that already represents [canonicalUrl], either
  /// as its submitted URL or as scraped metadata. Canonical URLs collapse
  /// tracking-parameter/redirect variants, so this catches duplicates the
  /// content hash cannot (#2483).
  Future<Source?> _findDuplicateByCanonicalUrl(String? canonicalUrl) async {
    final target = _normalizeUrlForDuplicateCheck(canonicalUrl);
    if (target == null) return null;
    try {
      final allResult = await _sourceRepository.getAll();
      for (final source in allResult.data ?? const <Source>[]) {
        if (_normalizeUrlForDuplicateCheck(source.sourceUrl) == target) {
          return source;
        }
        if (_normalizeUrlForDuplicateCheck(
              _canonicalUrlFromMeta(source.extractionMeta),
            ) ==
            target) {
          return source;
        }
      }
    } catch (e) {
      _logger.w('Failed to check duplicates by canonical URL', e);
    }
    return null;
  }

  static String? _canonicalUrlFromMeta(String extractionMeta) {
    if (extractionMeta.isEmpty) return null;
    try {
      final decoded = jsonDecode(extractionMeta);
      if (decoded is! Map<String, dynamic>) return null;
      final page = decoded[pageMetadataKey];
      if (page is Map) return page['canonicalUrl']?.toString();
    } catch (e) {
      _logger.w('Failed to decode extractionMeta for canonical URL', e);
    }
    return null;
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

  /// Picks the topic title an LLM/classification answer refers to (#682).
  ///
  /// An exact normalized match always wins, regardless of list order.
  /// Otherwise containment in either direction is accepted and the
  /// longest (most specific) candidate wins; ties break on the
  /// normalized title so the result never depends on insertion order.
  String? _bestMatchingTitle(String needle, Iterable<String> candidates) {
    final normalizedNeedle = needle.normalized;
    if (normalizedNeedle.isEmpty) return null;

    String? bestContainment;
    var bestContainmentLength = -1;
    for (final candidate in candidates) {
      final normalizedCandidate = candidate.normalized;
      if (normalizedCandidate.isEmpty) continue;
      if (normalizedCandidate == normalizedNeedle) return candidate;
      if (normalizedCandidate.contains(normalizedNeedle) ||
          normalizedNeedle.contains(normalizedCandidate)) {
        final length = normalizedCandidate.length;
        if (length > bestContainmentLength ||
            (length == bestContainmentLength &&
                bestContainment != null &&
                normalizedCandidate.compareTo(
                      bestContainment.normalized,
                    ) <
                    0)) {
          bestContainment = candidate;
          bestContainmentLength = length;
        }
      }
    }
    return bestContainment;
  }

  /// Repository counterpart of [_bestMatchingTitle] (#682): an exact
  /// normalized title match always wins; otherwise the longest stored
  /// title containing [topicTitle] wins (ties break on title, then id),
  /// so the result never depends on Hive insertion order.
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
      if (normalizedTitle.contains(normalizedNeedle)) {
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
        await _subjectRepository.init();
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

  Future<String> _resolveClassifiedTopic(
    String classifiedTopicName,
    List<String> possibleTopics,
    String subjectId,
  ) async {
    if (classifiedTopicName.isEmpty) return '';

    final topicTitle =
        _bestMatchingTitle(classifiedTopicName, possibleTopics);
    if (topicTitle == null) return '';

    return _findOrCreateTopicId(
      topicTitle,
      subjectId,
      'Auto-created from content classification',
    );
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
    try {
        final chunkResults = await _chunkedProcessor.generateQuestionsFromChunks(
          chunks: chunks,
          modelId: generationModelId,
          questionParser: QuestionParser(),
        );

      final seenTexts = <String>{};
      for (final chunkResult in chunkResults) {
        final qData = chunkResult.questionData;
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
      }
    } catch (e) {
      _logger.w('Chunked question generation failed, falling back to single-call', e);
      return _generateQuestions(
        chunks.map((c) => c.text).join('\n\n'),
        subjectId,
        topicId,
        sourceId,
        studentId,
        generationModelId,
        validator: validator,
        allowedTypes: allowedTypes,
      );
    }
    return questionIds;
  }

  Future<String> _classifyTopic(
    String content,
    List<String> possibleTopics,
    String classificationModelId,
    String subjectId,
  ) async {
    if (possibleTopics.isEmpty) return '';
    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.classifyUserPrompt(possibleTopics.join(', '), content);

      final result = await _llmService.chat(
        message: prompt,
        modelId: classificationModelId,
        systemPrompt: l10n.classifySystemPrompt,
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) return '';
      final response = result.data!;

      final cleaned = response.trim();
      final topicTitle = _bestMatchingTitle(cleaned, possibleTopics);
      if (topicTitle == null) return '';

      return await _findOrCreateTopicId(
        topicTitle,
        subjectId,
        'Auto-created from syllabus upload',
      );
    } catch (e) {
      _logger.w('Classification failed', e);
      return '';
    }
  }

  Future<List<String>> _extractTopicsFromSyllabus(
    String content,
    String subjectId,
    String classificationModelId,
  ) async {
    try {
      final prompt = 'Extract a list of topic names from the following syllabus content. '
          'Return ONLY a JSON array of strings, one per topic. No explanation, no extra text.'
          '\n\nContent:\n$content';

      final result = await _llmService.chat(
        message: prompt,
        modelId: classificationModelId,
        systemPrompt: 'You are a syllabus parser. Extract topic names as a JSON array of strings.',
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) return [];

      final response = result.data!.trim();
      final cleaned = response
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();

      List<String> topicNames;
      try {
        final decoded = jsonDecode(cleaned);
        if (decoded is List) {
          topicNames = decoded.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
        } else {
          return [];
        }
      } catch (e) {
        _logger.w('Failed to decode LLM topic list JSON, falling back to split parsing', e);
        topicNames = cleaned
            .split(RegExp(r'[\n,]+'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty && !s.startsWith('[') && !s.startsWith(']'))
            .toList();
      }

      if (topicNames.isEmpty) return [];

      // Dedupe within the extracted list first so the same syllabus name
      // stated twice does not create two topics (#340).
      final seenNames = <String>{};
      final uniqueNames = <String>[];
      for (final name in topicNames) {
        if (seenNames.add(name.normalized)) uniqueNames.add(name);
      }

      final createdIds = <String>[];
      await _topicRepository.init();
      final existingResult = await _topicRepository.getAll();
      if (existingResult.isFailure) {
        _logger.w(
          'Failed to load existing topics for syllabus dedupe',
          existingResult.error,
        );
      }
      final existingTopics = existingResult.data ?? <Topic>[];
      await _subjectRepository.init();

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
          syllabusText: '',
        );
        final createResult = await _topicRepository.create(topic);
        if (createResult.isFailure) {
          _logger.w(
            'Failed to auto-create syllabus topic "$name" under subject $subjectId',
            createResult.error,
          );
          // Skip topics that were not persisted; their ids must not be
          // linked to the subject or returned to the caller.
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
          continue;
        }
        createdIds.add(topic.id);
        _logger.i('Auto-created syllabus topic "$name" under subject $subjectId');
      }

      return createdIds;
    } catch (e) {
      _logger.w('Failed to extract topics from syllabus', e);
      return [];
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
  }) async {
    final questionIds = <String>[];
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
      // Single-chunk path: this chunk represents the whole source, so apply the
      // per-chunk cap to prevent a dense page from flooding the bank in one
      // call. Excess is logged for follow-up prep.
      final clamped = parsed.take(ChunkedContentProcessor.maxQuestionsPerChunk).toList();
      if (parsed.length > ChunkedContentProcessor.maxQuestionsPerChunk) {
        _logger.i(
          'Clamping ${parsed.length} generated questions to per-chunk cap of '
          '${ChunkedContentProcessor.maxQuestionsPerChunk}; overflow queued '
          'for follow-up prep',
        );
      }
      for (final qData in clamped) {
        if (!_isValidGeneratedQuestion(qData, validator: validator, allowedTypes: allowedTypes)) {
          _logger.w('Skipping invalid question: ${qData['text']}');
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
