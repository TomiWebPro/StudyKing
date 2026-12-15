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
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/lessons/services/slide_deck_generator.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';

typedef QuestionValidator = bool Function(Map<String, dynamic> questionData);
typedef ProcessingProgressCallback =
    void Function(ProcessingStatus status, String stageDescription);

/// Per-run failure accounting for one [ContentPipeline] invocation
/// (#1638, #1636). A fresh instance is created for every run and threaded
/// through the stages, so overlapping runs on the shared singleton pipeline
/// never reset or read each other's counts. Direct (single-chunk) LLM
/// failures increment [failedChunkCount] here exactly like chunked-path
/// failures reported via the processor's `onChunkFailed` callback, so the
/// completion gate consults one honest per-run counter instead of reading
/// shared processor state.
class _PipelineRunState {
  /// Chunk-level LLM failures from ChunkedContentProcessor plus direct
  /// single-call LLM failures (classification, summary, syllabus parse,
  /// question generation).
  int failedChunkCount = 0;

  /// Generated questions whose repository create failed during this run
  /// (#826). Surfaced on the source instead of silently dropping them.
  int failedQuestionSaveCount = 0;

  bool cancelled = false;
}

class ContentPipeline {
  final LlmService _llmService;
  final SourceRepository _sourceRepository;

  SourceRepository get sourceRepository => _sourceRepository;
  final TopicRepository _topicRepository;
  final QuestionRepository _questionRepository;
  final LessonAgentService? _lessonAgentService;
  final SlideDeckGenerator? _slideDeckGenerator;
  final FlashcardGenerator? _flashcardGenerator;
  final DocumentExtractor _documentExtractor;
  final WebScraper _webScraper;
  final ChunkedContentProcessor _chunkedProcessor;
  final SubjectRepository _subjectRepository;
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
           documentExtractor ??
           DocumentExtractor(
             llmService: llmService,
             modelId: transcriptionModelId,
             localeName: localeName,
             asrEngine: asrEngine,
           ),
        _webScraper = webScraper ?? WebScraper(),
       _chunkedProcessor =
           chunkedProcessor ??
           ChunkedContentProcessor(
             llmService: llmService,
             localeName: localeName,
             feature: feature,
           ),
        _subjectRepository = subjectRepository ?? SubjectRepository(),
        _localeName = localeName,
        _feature = feature;

  /// Runs currently in flight on this (singleton) pipeline (#1638), so
  /// [cancel] can mark every active run's per-run state. Failure counters
  /// themselves live on each [_PipelineRunState], never here.
  final Set<_PipelineRunState> _activeRuns = {};

  void cancel() {
    for (final run in _activeRuns) {
      run.cancelled = true;
    }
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
  }) async {
    try {
      final contentHash = _computeContentHash(content);
      final duplicateResult = await _findDuplicateByHash(contentHash);
      if (duplicateResult.isFailure) {
        // A failed read must not be treated as "no existing data" (#1639):
        // abort instead of silently creating a duplicate source.
        _logger.w(
          'Failed to check for duplicate sources',
          duplicateResult.error,
        );
        return Result.failure(
          'Failed to check for duplicate sources: ${duplicateResult.error}',
        );
      }
      final duplicate = duplicateResult.data;
      if (duplicate != null) {
        return Result.failure('DUPLICATE:${duplicate.id}:${duplicate.title}');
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

  String _computeContentHash(String content) {
    final bytes = utf8.encode(content);
    return sha256.convert(bytes).toString();
  }

  /// Looks up a stored source with [hash]. A failed read is reported as a
  /// failure rather than "no duplicate" (#1639), so duplicate-sensitive
  /// creation aborts instead of silently creating a duplicate.
  Future<Result<Source?>> _findDuplicateByHash(String hash) async {
    try {
      final allResult = await _sourceRepository.getAll();
      if (allResult.isFailure) {
        _logger.w('Failed to check duplicates', allResult.error);
        return Result.failure(
          allResult.error ?? 'Failed to load sources for duplicate check',
        );
      }
      for (final s in allResult.data ?? []) {
        if (s.contentHash == hash) return Result.success(s);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to check duplicates', e);
      return Result.failure(e.toString());
    }
  }

  String userFriendlyError(dynamic error) {
    final l10n = _l10n;
    final msg = error.toString();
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
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    QuestionValidator? validator,
    List<String> allowedQuestionTypes = _defaultAllowedTypes,
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
  }) {
    // Per-run state (#1638): every invocation gets fresh failure counters
    // and a fresh cancel flag, registered so cancel() can reach it while
    // (and only while) the run is in flight.
    final run = _PipelineRunState();
    _activeRuns.add(run);
    return _processFullPipelineBody(
      run,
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
      validator: validator,
      allowedQuestionTypes: allowedQuestionTypes,
      onProgress: onProgress,
      existingSourceId: existingSourceId,
      oldQuestionIds: oldQuestionIds,
    ).whenComplete(() => _activeRuns.remove(run));
  }

  Future<Result<Source>> _processFullPipelineBody(
    _PipelineRunState run, {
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
    QuestionValidator? validator,
    List<String> allowedQuestionTypes = _defaultAllowedTypes,
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
  }) async {
    // The shared processor's cancel flag is reset for this run (see the
    // reset() call before classification); per-run cancel state lives on
    // [run], so this never touches another in-flight run's accounting.
    final sourceId = existingSourceId ?? IdGenerator.generate('src');
    Source source;
    try {
      final contentHash = _computeContentHash(content);
      Source? existing;
      if (existingSourceId == null) {
        final duplicateResult = await _findDuplicateByHash(contentHash);
        if (duplicateResult.isFailure) {
          // A failed read must not be treated as "no existing data"
          // (#1639): abort instead of silently creating a duplicate.
          _logger.w(
            'Failed to check for duplicate sources',
            duplicateResult.error,
          );
          return Result.failure(
            'Failed to check for duplicate sources: ${duplicateResult.error}',
          );
        }
        final duplicate = duplicateResult.data;
        if (duplicate != null && duplicate.id != sourceId) {
          return Result.failure('DUPLICATE:${duplicate.id}:${duplicate.title}');
        }
      } else {
        // Reprocess (#1311): load the existing record and stage results
        // onto it via copyWith, preserving createdAt, contentHash and the
        // generated-* links unless a stage deliberately replaces them.
        final existingResult = await _sourceRepository.get(existingSourceId);
        if (existingResult.isSuccess) {
          existing = existingResult.data;
          if (existing == null) {
            _logger.w(
              'No existing source $existingSourceId found for reprocess; '
              'starting from a fresh record',
            );
      }
        } else {
          _logger.w(
            'Failed to load existing source $existingSourceId for '
            'reprocess preservation; starting from a fresh record',
            existingResult.error,
          );
        }
      }
      if (existing == null) {
      source = Source(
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
      );
      } else {
        // Preserve identity/metadata of the existing record (#1311).
        // contentHash is kept when the content being reprocessed is the
        // record's own content/extracted text (the reprocessSource path);
        // genuinely new content gets a freshly computed hash.
        final preserveHash =
            existing.contentHash.isNotEmpty &&
            (content == existing.content || content == existing.extractedText);
        source = existing.copyWith(
          title: title,
          type: type,
          content: content,
          subjectId: subjectId.isNotEmpty ? subjectId : existing.subjectId,
          topicId: topicId.isNotEmpty ? topicId : existing.topicId,
          syllabusId: syllabusId.isNotEmpty ? syllabusId : existing.syllabusId,
          sourceUrl: sourceUrl.isNotEmpty ? sourceUrl : existing.sourceUrl,
          studentId: studentId.isNotEmpty ? studentId : existing.studentId,
          language: language.isNotEmpty ? language : existing.language,
          processingStatus: ProcessingStatus.pending.name,
          contentHash: preserveHash ? existing.contentHash : contentHash,
          errorMessage: '',
        );
      }
      final persistResult = existingSourceId != null
          ? await _sourceRepository.save(sourceId, source)
          : await _sourceRepository.create(source);
      if (persistResult.isFailure) {
        _logger.w('Failed to persist source ${source.id}', persistResult.error);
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
      if (run.cancelled) return Result.failure('Pipeline cancelled');
      onProgress?.call(
        ProcessingStatus.extracting,
        _l10n.pipelineStageExtracting,
      );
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
          figuresJson: '',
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

      updated = updated.copyWith(
        extractedText: extractionResult.text,
        extractionMethod: extractionResult.extractionMethod,
        chunks: _chunksToJson(chunks),
        figuresJson: extractionResult.figuresToJson(),
        extractionMeta: jsonEncode(extractionResult.toMetaJson()),
      );
      final extractionSave = await _saveSource(updated);
      if (extractionSave.isFailure) {
        return Result.failure(extractionSave.error);
      }
      _logger.d(
        'Stage 1 complete: text extracted (${extractionResult.text.length} chars) via ${extractionResult.extractionMethod}',
      );

      // Resets the shared processor's cancel flag for this run. Failure
      // counts are per-run ([run]) and are not affected by this call, so
      // an overlapping run starting here cannot wipe this run's counts
      // (#1638).
      _chunkedProcessor.reset();

      if (run.cancelled) return Result.failure('Pipeline cancelled');
      if (possibleTopics.isNotEmpty) {
        onProgress?.call(
          ProcessingStatus.classifying,
          _l10n.pipelineStageClassifyingTopic,
        );
        updated = _updateStatus(updated, ProcessingStatus.classifying);

        String matchedTopicId;
        String matchedTopicConfidence;
        if (chunks.length > 1) {
          final classificationResult = await _chunkedProcessor.classifyChunks(
            chunks: chunks,
            possibleTopics: possibleTopics,
            modelId: classificationModelId,
            subjectId: subjectId,
            onChunkFailed: () => run.failedChunkCount++,
          );
          matchedTopicId = await _resolveClassifiedTopic(
            classificationResult.topicId,
            possibleTopics,
            subjectId,
          );
          matchedTopicConfidence = classificationResult.confidence
              .toStringAsFixed(2);
          _logger.d(
            'Chunked classification: topic="${classificationResult.topicId}" confidence=${classificationResult.confidence.toStringAsFixed(2)}',
          );
        } else {
          final classifyResult = await _classifyTopic(
            textToClassify,
            possibleTopics,
            classificationModelId,
            subjectId,
          );
          if (classifyResult.isFailure) {
            // Direct single-call failure counts into this run's counter
            // (#1636) so the completion gate can refuse to complete a
            // source that produced nothing.
            run.failedChunkCount++;
            _logger.w(
              'Stage 2 failed: topic classification failed for source '
              '$sourceId: ${classifyResult.error}',
            );
            matchedTopicId = '';
          } else {
            matchedTopicId = classifyResult.data ?? '';
          }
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
        _logger.d('Stage 2 complete: topic classified');
        } else {
          _logger.w('Stage 2 produced no topic for source $sourceId');
        }
      } else if (subjectId.isNotEmpty && type == SourceType.syllabus) {
        onProgress?.call(
          ProcessingStatus.classifying,
          _l10n.pipelineStageExtractingSyllabusTopics,
        );
        updated = _updateStatus(updated, ProcessingStatus.classifying);
        final extractedResult = await _extractTopicsFromSyllabus(
          textToClassify,
          subjectId,
          classificationModelId,
        );
        if (extractedResult.isFailure) {
          // Surface syllabus parse / existing-topic load failures (#1636,
          // #1639) instead of silently treating them as "no topics":
          // count the failure for the completion gate and record it on
          // the source.
          run.failedChunkCount++;
          _logger.w(
            'Stage 2 alternative failed: syllabus topic extraction failed '
            'for source $sourceId: ${extractedResult.error}',
          );
          updated = _withExtractionMeta(
            updated.copyWith(
              errorMessage:
                  'Syllabus topic extraction failed: ${extractedResult.error}',
            ),
            'syllabusTopicExtractionFailed',
            true,
          );
          final syllabusFailureSave = await _saveSource(updated);
          if (syllabusFailureSave.isFailure) {
            return Result.failure(syllabusFailureSave.error);
          }
        } else if ((extractedResult.data ?? []).isNotEmpty) {
          final extractedTopicIds = extractedResult.data!;
          updated = updated.copyWith(topicId: extractedTopicIds.first);
          final syllabusSave = await _saveSource(updated);
          if (syllabusSave.isFailure) {
            return Result.failure(syllabusSave.error);
          }
          _logger.d(
            'Stage 2 alternative: ${extractedTopicIds.length} topics extracted from syllabus',
          );
        }
      }

      if (run.cancelled) return Result.failure('Pipeline cancelled');
      onProgress?.call(
        ProcessingStatus.summarizing,
        _l10n.pipelineStageSummarizing,
      );
      updated = _updateStatus(updated, ProcessingStatus.summarizing);

      String summary = '';
      if (chunks.length > 1) {
        final summaryResult = await _chunkedProcessor
            .generateConsolidatedSummary(
          chunks: chunks,
          modelId: summarizationModelId,
              onChunkFailed: () => run.failedChunkCount++,
        );
        if (summaryResult.isFailure) {
          _logger.w(
            'Failed to generate consolidated summary: ${summaryResult.error}',
          );
        } else {
          summary = summaryResult.data ?? '';
        }
      } else {
        final singleSummaryResult = await _generateSummary(
          textToClassify,
          summarizationModelId,
        );
        if (singleSummaryResult.isFailure) {
          // Direct single-call failure counts into this run's counter
          // (#1636) so the completion gate sees it.
          run.failedChunkCount++;
          _logger.w(
            'Stage 3 failed: summary generation failed for source '
            '$sourceId: ${singleSummaryResult.error}',
          );
        } else {
          summary = singleSummaryResult.data ?? '';
        }
      }

      if (summary.isNotEmpty) {
        updated = updated.copyWith(summary: summary);
        final summarySave = await _saveSource(updated);
        if (summarySave.isFailure) {
          return Result.failure(summarySave.error);
        }
      _logger.d('Stage 3 complete: summary generated');
      } else {
        _logger.w('Stage 3 produced no summary for source $sourceId');
      }

      if (run.cancelled) return Result.failure('Pipeline cancelled');
      if (generateQuestions) {
        onProgress?.call(
          ProcessingStatus.generatingQuestions,
          _l10n.pipelineStageGeneratingQuestions,
        );
        updated = _updateStatus(updated, ProcessingStatus.generatingQuestions);

        List<String> questionIds;
        if (chunks.length > 1) {
          questionIds = await _generateQuestionsChunked(
            run: run,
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
            run: run,
            validator: validator,
            allowedTypes: allowedQuestionTypes,
          );
        }

        // Surface failed question persists (#826): a discarded create
        // Result must never let the source complete as if every generated
        // question reached the bank. The count is this run's own (#1638).
        final failedQuestionSaves = run.failedQuestionSaveCount;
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

        if (run.cancelled) return Result.failure('Pipeline cancelled');
        onProgress?.call(
          ProcessingStatus.validating,
          _l10n.pipelineStageValidatingQuestions,
        );
        updated = _updateStatus(updated, ProcessingStatus.validating);
        final validationResults = _validateGeneratedQuestions(
          updated,
          questionIds,
        );
        if (validationResults.isNotEmpty) {
          _logger.w('Question validation warnings: $validationResults');
        }
        updated = _updateStatus(updated, ProcessingStatus.completed);

        if (updated.topicId.isEmpty && questionIds.isNotEmpty) {
          _logger.w(
            'Questions generated with empty topicId for source ${updated.id}',
          );
        }
      }

      if (run.cancelled) return Result.failure('Pipeline cancelled');
      if (generateLessons &&
          _lessonAgentService != null &&
          updated.topicId.isNotEmpty) {
        onProgress?.call(
          ProcessingStatus.generatingQuestions,
          _l10n.pipelineStageGeneratingLesson,
        );
        final textForLesson = updated.extractedText.isNotEmpty
            ? updated.extractedText
            : content;
        final lesson = await _lessonAgentService.generateLessonFromSource(
          subjectId: updated.subjectId.isNotEmpty
              ? updated.subjectId
              : subjectId,
          topicId: updated.topicId,
          topicTitle: title,
          sourceContent: textForLesson,
          localeName: _localeName,
        );
        if (lesson == null) {
          // #825: a null lesson (LLM failure, empty blocks, or a failed
          // repository create) must not be reported as a completed lesson.
          // Record a partial-failure marker on the source instead.
          const lessonFailureMessage =
              'Lesson generation failed for this source; no lesson was generated.';
          _logger.w(
            'Stage 5 failed: lesson generation returned no lesson '
            'for source ${updated.id}',
          );
          updated = _withExtractionMeta(
            updated.copyWith(errorMessage: lessonFailureMessage),
            'lessonGenerationFailed',
            true,
          );
          final lessonSave = await _saveSource(updated);
          if (lessonSave.isFailure) {
            return Result.failure(lessonSave.error);
          }
        } else {
          _logger.d('Stage 5 complete: lesson generated from source');
        }
      }

      if (run.cancelled) return Result.failure('Pipeline cancelled');
      if (generateSlideDecks &&
          _slideDeckGenerator != null &&
          updated.topicId.isNotEmpty) {
        onProgress?.call(
          ProcessingStatus.generatingQuestions,
          _l10n.pipelineStageGeneratingSlideDeck,
        );
        final textForSlideDeck = updated.extractedText.isNotEmpty
            ? updated.extractedText
            : content;
        final slideDeckResult = await _slideDeckGenerator.generateSlideDeck(
          subjectId: updated.subjectId.isNotEmpty
              ? updated.subjectId
              : subjectId,
          topicId: updated.topicId,
          topicTitle: title,
          sourceContent: textForSlideDeck,
          localeName: _localeName,
        );
        if (slideDeckResult.isSuccess) {
          _logger.d('Stage 6 complete: slide deck generated from source');
        } else {
          _logger.w(
            'Stage 6 failed: slide deck was not persisted: '
            '${slideDeckResult.error}',
          );
        }
      }

      if (run.cancelled) return Result.failure('Pipeline cancelled');
      if (generateFlashcards &&
          _flashcardGenerator != null &&
          updated.topicId.isNotEmpty) {
        onProgress?.call(
          ProcessingStatus.generatingFlashcards,
          _l10n.pipelineStageGeneratingFlashcards,
        );
        updated = _updateStatus(updated, ProcessingStatus.generatingFlashcards);
        final textForFlashcards = updated.extractedText.isNotEmpty
            ? updated.extractedText
            : content;
        final flashcardResult = await _flashcardGenerator.generateFlashcards(
          content: textForFlashcards,
          sourceId: sourceId,
          topicId: updated.topicId,
          subjectId: updated.subjectId.isNotEmpty
              ? updated.subjectId
              : subjectId,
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
        }
        _logger.d(
          'Stage 7 complete: ${flashcardResult.data?.length ?? 0} flashcards generated from source',
        );
      }

      // Surface LLM failures regardless of which optional stages were
      // requested (#681). Previously this ran only inside the
      // generateQuestions branch, so with generateQuestions: false a
      // failing LLM still completed with no topic, summary or error.
      // The count is this run's own (#1638) and includes direct
      // single-call failures (#1636), not just chunked-processor
      // failures, so the no-output gate fires on the single-chunk path
      // too. Partial failures keep the failure count in extractionMeta
      // and complete; when nothing was produced at all, refuse to
      // complete.
      final failedChunks = run.failedChunkCount;
      if (failedChunks > 0) {
        final currentMeta =
            jsonDecode(
                  updated.extractionMeta.isNotEmpty
            ? updated.extractionMeta
                      : '{}',
                )
                as Map<String, dynamic>;
        currentMeta['failedChunkCount'] = failedChunks;
        final nothingProduced =
            updated.topicId.isEmpty &&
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

      if (run.cancelled) return Result.failure('Pipeline cancelled');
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
    QuestionValidator? validator,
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

  List<String> _validateGeneratedQuestions(
    Source source,
    List<String> questionIds,
  ) {
    final warnings = <String>[];
    if (questionIds.isEmpty) {
      warnings.add('No questions were generated for source ${source.id}');
    }
    return warnings;
  }

  Future<Result<String>> fetchAndScrapeUrl(String url) async {
    final result = await _webScraper.fetchPageContent(url);
    return result.map((page) => page.content);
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
  Topic? _bestMatchingTopic(String topicTitle, List<Topic> topics) {
    final normalizedNeedle = topicTitle.normalized;
    if (normalizedNeedle.isEmpty) return null;

    Topic? bestContainment;
    var bestContainmentLength = -1;
    for (final topic in topics) {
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
      if (topicsResult.isFailure) {
        // A failed read is not "no existing topics" (#1639): do not
        // auto-create a possibly-duplicate topic on a guess.
        _logger.w(
          'Failed to load topics while resolving "$topicTitle"',
          topicsResult.error,
        );
        return '';
      }
      final topicMatch = _bestMatchingTopic(
        topicTitle,
        topicsResult.data ?? [],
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
    required _PipelineRunState run,
    required List<SourceChunk> chunks,
    required String subjectId,
    required String topicId,
    required String sourceId,
    required String studentId,
    required String generationModelId,
    QuestionValidator? validator,
    List<String> allowedTypes = _defaultAllowedTypes,
  }) async {
    final questionIds = <String>[];
    try {
        final chunkResults = await _chunkedProcessor.generateQuestionsFromChunks(
          chunks: chunks,
          modelId: generationModelId,
          questionParser: QuestionParser(),
        onChunkFailed: () => run.failedChunkCount++,
        );

      final seenTexts = <String>{};
      for (final chunkResult in chunkResults) {
        final qData = chunkResult.questionData;
        final text = qData['text'] as String? ?? '';

        final normalizedText = text.normalized;
        if (seenTexts.contains(normalizedText)) {
          _logger.d('Skipping duplicate question: $text');
          continue;
        }
        seenTexts.add(normalizedText);

        if (!_isValidGeneratedQuestion(qData, validator: validator, allowedTypes: allowedTypes)) {
          _logger.w('Skipping invalid question: $text');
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
          questionIds.add(qId);
        } else {
          run.failedQuestionSaveCount++;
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
        run: run,
        validator: validator,
        allowedTypes: allowedTypes,
      );
    }
    return questionIds;
  }

  /// Single-chunk topic classification. LLM failures are returned as
  /// [Result.failure] (#1636) instead of an empty string indistinguishable
  /// from "no topic matched", so the caller can count them in the run's
  /// failure accounting and the completion gate can refuse to complete a
  /// source that produced nothing.
  Future<Result<String>> _classifyTopic(
    String content,
    List<String> possibleTopics,
    String classificationModelId,
    String subjectId,
  ) async {
    if (possibleTopics.isEmpty) return Result.success('');
    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.classifyUserPrompt(
        possibleTopics.join(', '),
        content,
      );

      final result = await _llmService.chat(
        message: prompt,
        modelId: classificationModelId,
        systemPrompt: l10n.classifySystemPrompt,
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) {
        _logger.w('Classification failed', result.error);
        return Result.failure(result.error ?? 'Classification failed');
      }
      final response = result.data!;

      final cleaned = response.trim();
      final topicTitle = _bestMatchingTitle(cleaned, possibleTopics);
      if (topicTitle == null) return Result.success('');

      final topicId = await _findOrCreateTopicId(
        topicTitle,
        subjectId,
        'Auto-created from syllabus upload',
      );
      return Result.success(topicId);
    } catch (e) {
      _logger.w('Classification failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Extracts (and creates/links) topics from syllabus [content].
  ///
  /// LLM parse failures and existing-topic load failures are returned as
  /// [Result.failure] (#1636, #1639) instead of an empty list
  /// indistinguishable from "this syllabus has no topics": a failed
  /// existing-topic read aborts creation entirely rather than recreating
  /// every topic under the subject.
  Future<Result<List<String>>> _extractTopicsFromSyllabus(
    String content,
    String subjectId,
    String classificationModelId,
  ) async {
    try {
      final prompt =
          'Extract a list of topic names from the following syllabus content. '
          'Return ONLY a JSON array of strings, one per topic. No explanation, no extra text.'
          '\n\nContent:\n$content';

      final result = await _llmService.chat(
        message: prompt,
        modelId: classificationModelId,
        systemPrompt:
            'You are a syllabus parser. Extract topic names as a JSON array of strings.',
        feature: _feature,
        taskType: _feature,
      );
      if (result.isFailure) {
        _logger.w('Syllabus topic extraction LLM call failed', result.error);
        return Result.failure(
          result.error ?? 'Syllabus topic extraction failed',
        );
      }

      final response = result.data!.trim();
      final cleaned = response
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();

      List<String> topicNames;
      try {
        final decoded = jsonDecode(cleaned);
        if (decoded is List) {
          topicNames = decoded
              .whereType<String>()
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();
        } else {
          _logger.w('Syllabus topic extraction returned a non-list response');
          return Result.failure(
            'Syllabus topic extraction returned a non-list response',
          );
        }
      } catch (e) {
        _logger.w(
          'Failed to decode LLM topic list JSON, falling back to split parsing',
          e,
        );
        topicNames = cleaned
            .split(RegExp(r'[\n,]+'))
            .map((s) => s.trim())
            .where(
              (s) => s.isNotEmpty && !s.startsWith('[') && !s.startsWith(']'),
            )
            .toList();
      }

      if (topicNames.isEmpty) return Result.success([]);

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
        // Do not equate a failed read with "no existing topics" (#1639):
        // abort creation instead of recreating every syllabus topic.
        _logger.w(
          'Failed to load existing topics for syllabus dedupe',
          existingResult.error,
        );
        return Result.failure(
          existingResult.error ??
              'Failed to load existing topics for syllabus dedupe',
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
        _logger.i(
          'Auto-created syllabus topic "$name" under subject $subjectId',
        );
      }

      return Result.success(createdIds);
    } catch (e) {
      _logger.w('Failed to extract topics from syllabus', e);
      return Result.failure(e.toString());
    }
  }

  /// Single-chunk summary generation. LLM failures are returned as
  /// [Result.failure] (#1636) instead of an empty string, so the caller
  /// can count them in the run's failure accounting.
  Future<Result<String>> _generateSummary(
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
      if (result.isFailure) {
        _logger.w('Summary generation failed', result.error);
        return Result.failure(result.error ?? 'Summary generation failed');
      }
      final response = result.data!;

      return Result.success(response.trim());
    } catch (e) {
      _logger.w('Summary generation failed', e);
      return Result.failure(e.toString());
    }
  }

  QuestionType? _parseQuestionType(String typeStr) {
    for (final t in QuestionType.values) {
      if (t.name == typeStr) return t;
    }
    return null;
  }

  static const List<String> _defaultAllowedTypes = [
    'singleChoice',
    'multiChoice',
    'typedAnswer',
    'mathExpression',
    'essay',
    'canvas',
    'graphDrawing',
    'stepByStep',
    'fileUpload',
    'audioRecording',
  ];

  Future<List<String>> _generateQuestions(
    String content,
    String subjectId,
    String topicId,
    String sourceId,
    String studentId,
    String generationModelId, {
    required _PipelineRunState run,
    QuestionValidator? validator,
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
      if (result.isFailure) {
        // Direct single-call failure counts into this run's counter
        // (#1636) so the completion gate sees it even though the
        // chunked processor was never involved.
        run.failedChunkCount++;
        _logger.w(
          'Question generation failed for source $sourceId',
          result.error,
        );
        return [];
      }
      final response = result.data!;

      final parsed = _parseQuestionResponse(response);
      // Single-chunk path: this chunk represents the whole source, so apply the
      // per-chunk cap to prevent a dense page from flooding the bank in one
      // call. Excess is logged for follow-up prep.
      final clamped = parsed
          .take(ChunkedContentProcessor.maxQuestionsPerChunk)
          .toList();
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
          run.failedQuestionSaveCount++;
          _logger.w(
            'Failed to persist generated question $qId for source $sourceId',
            result.error,
          );
        }
      }
    } catch (e) {
      run.failedChunkCount++;
      _logger.w('Question generation failed', e);
    }
    return questionIds;
  }

  bool _isValidGeneratedQuestion(
    Map<String, dynamic> qData, {
    QuestionValidator? validator,
    List<String> allowedTypes = _defaultAllowedTypes,
  }) {
    final text = qData['text'] as String? ?? '';
    if (text.isEmpty) return false;

    final typeStr = qData['type'] as String? ?? 'singleChoice';
    if (!allowedTypes.contains(typeStr)) return false;

    final questionType = _parseQuestionType(typeStr);
    if (questionType == null) return false;

    switch (questionType) {
      case QuestionType.singleChoice:
      case QuestionType.multiChoice:
        final options = (qData['options'] as List<dynamic>?)?.cast<String>() ?? [];
        if (options.length < 2) return false;
        final correctAnswer = qData['correctAnswer'] as String? ?? '';
        if (correctAnswer.isEmpty) return false;
        if (!options.contains(correctAnswer)) return false;
        break;
      case QuestionType.typedAnswer:
      case QuestionType.mathExpression:
      case QuestionType.essay:
        final correctAnswer = qData['correctAnswer'] as String? ?? '';
        if (correctAnswer.isEmpty) return false;
        break;
      case QuestionType.canvas:
      case QuestionType.graphDrawing:
        break;
      case QuestionType.stepByStep:
      case QuestionType.fileUpload:
      case QuestionType.audioRecording:
        break;
    }

    final explanation = qData['explanation'] as String? ?? '';
    if (explanation.isEmpty) return false;

    if (validator != null && !validator(qData)) return false;

    return true;
  }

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
