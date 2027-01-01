import 'dart:async' show Completer, TimeoutException;
import 'dart:convert' show utf8, jsonDecode, jsonEncode, base64Encode;
import 'dart:io' show Directory, File, FileSystemException;
import 'dart:typed_data' show Uint8List;
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/local_file_uri.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/services/slide_deck_generator.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/data/adapters/subject_adapter.dart';
import 'package:studyking/features/subjects/data/adapters/topic_adapter.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';

class FakeLlmService extends LlmService {
  final String response;

  FakeLlmService([this.response = 'llm-response'])
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    return Result.success(response);
  }
}

/// Default pipeline model: one usable question for generation prompts, so a
/// run that asks for questions is productive (#4199).
class QuestionAnsweringLlmService extends FakeLlmService {
  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    final generation =
        lookupAppLocalizations(const Locale('en')).generateQuestionSystemPrompt;
    final spanish =
        lookupAppLocalizations(const Locale('es')).generateQuestionSystemPrompt;
    return Result.success(
      systemPrompt!.startsWith(generation) || systemPrompt.startsWith(spanish)
          ? usableQuestionReply
          : response,
    );
  }
}

final usableQuestionReply = jsonEncode([
  {
    'text': 'What does photosynthesis produce?',
    'type': 'singleChoice',
    'options': ['Glucose', 'Iron'],
    'correctAnswer': 'Glucose',
    'explanation': 'Plants make glucose.',
    'difficulty': 1,
  }
]);

class PromptCapturingLlmService extends FakeLlmService {
  PromptCapturingLlmService(super.response);
  final List<String> prompts = [];

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    prompts.add(message);
    return Result.success(response);
  }
}

/// A valid structured topic answer for the LLM classifier: a choice over the
/// candidate keys `t0..tN` it was prompted with, never free text (#3304).
String topicChoiceAnswer(
  List<String> topics,
  String title, {
  double confidence = 0.9,
}) {
  final chosen = topics.indexOf(title);
  assert(chosen >= 0, '$title is not one of $topics');
  return jsonEncode({
    'type': 'choice',
    'choice': 't$chosen',
    'confidence': confidence,
    'probabilities': {
      for (var i = 0; i < topics.length; i++) 't$i': i == chosen ? confidence : 0,
      'unsure': 1 - confidence,
    },
  });
}

/// Hand-written fake that records the model ID and feature of every
/// chat call so tests can assert per-task model routing.
class ModelCapturingLlmService extends QuestionAnsweringLlmService {
  final List<String> capturedModelIds = [];
  final List<String> prompts = [];
  final List<String> capturedFeatures = [];

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    capturedModelIds.add(modelId);
    prompts.add(message);
    capturedFeatures.add(feature);
    return super.chat(
      message: message,
      modelId: modelId,
      systemPrompt: systemPrompt,
    );
  }
}

/// Hand-written fake that replays a script of chat results in call order and
/// repeats the last entry once the script is exhausted. Lets single-chunk
/// failure-path tests (#2530) fail specific stages deterministically.
class ScriptedLlmService extends LlmService {
  final List<Result<String>> script;
  int calls = 0;

  ScriptedLlmService(this.script)
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    final index = calls < script.length ? calls : script.length - 1;
    calls++;
    return script[index];
  }
}

class FakeOcrEngine implements OcrEngine {
  @override
  String get name => 'fake';
  @override
  bool get supportsConfidence => false;
  @override
  Future<Result<OcrEngineResult>> recognize(OcrImageInput input) async =>
      Result.success(const OcrEngineResult(text: '', engineName: 'fake'));
}

/// OCR engine that fails the test when invoked: reprocessing a source with
/// stored text must never send that text back through OCR (#3335).
class ThrowingOcrEngine implements OcrEngine {
  int calls = 0;

  @override
  String get name => 'throwing';
  @override
  bool get supportsConfidence => false;
  @override
  Future<Result<OcrEngineResult>> recognize(OcrImageInput input) async {
    calls++;
    throw StateError('OCR must not run when stored extracted text is reused');
  }
}

class FakeOcrExtractor extends OcrExtractor {
  FakeOcrExtractor()
      : super(
          mode: OcrMode.fast,
          modelId: 'fake-model',
          localeName: 'en',
          mlKitEngine: FakeOcrEngine(),
          llmEngine: FakeOcrEngine(),
        );
  @override
  Future<OcrExtractionResult> extractText({
    required String rawContent,
    required String? sourceUrl,
    String? sessionId,
    String? pickedFilePath,
  }) async =>
      const OcrExtractionResult(text: '', extractionMethod: 'x');
}

class FakePdfExtractor extends PdfExtractor {
  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.success(const PdfExtractionResult(text: '', extractionMethod: 'fake'));
}

class FakeTranscriptionExtractor extends TranscriptionExtractor {
  FakeTranscriptionExtractor() : super(modelId: 'm', localeName: 'en');
  @override
  Future<TranscriptionResult> transcribeVideo({
    required String rawContent,
    required String? sourceUrl,
  }) async =>
      const TranscriptionResult(text: '', extractionMethod: 'fake');
  @override
  Future<TranscriptionResult> transcribeAudio({
    required String rawContent,
    required String? sourceUrl,
  }) async =>
      const TranscriptionResult(text: '', extractionMethod: 'fake');
}

class FakeDocumentExtractor extends DocumentExtractor {
  final ExtractionResult resultToReturn;
  bool extractTextCalled = false;

  FakeDocumentExtractor(this.resultToReturn, {super.maxInputBytes})
      : super(
          modelId: 'm',
          localeName: 'en',
          ocrExtractor: FakeOcrExtractor(),
          pdfExtractor: FakePdfExtractor(),
          transcriptionExtractor: FakeTranscriptionExtractor(),
        );

  @override
  Future<Result<ExtractionResult>> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
    String? pickedFilePath,
  }) async {
    extractTextCalled = true;
    return Result.success(resultToReturn);
  }

  @override
  void dispose() {}
}

/// Extractor that actually honours `file://` content: it reads the referenced
/// file and fails explicitly when it is gone, so tests can prove a saved
/// source still resolves after the original picker file is deleted (#2471).
class FileAwareDocumentExtractor extends DocumentExtractor {
  FileAwareDocumentExtractor()
      : super(
          modelId: 'm',
          localeName: 'en',
          ocrExtractor: FakeOcrExtractor(),
          pdfExtractor: FakePdfExtractor(),
          transcriptionExtractor: FakeTranscriptionExtractor(),
        );

  @override
  Future<Result<ExtractionResult>> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
    String? pickedFilePath,
  }) async {
    if (rawContent.startsWith('file://')) {
      final file = File(rawContent.substring(7));
      if (!file.existsSync()) {
        return Result.success(ExtractionResult(
          text: '',
          extractionMethod: 'file_missing',
          errorMessage: 'The file could not be found.',
        ));
      }
      return Result.success(ExtractionResult(
        text: await file.readAsString(),
        extractionMethod: 'file_read',
      ));
    }
    return Result.success(
        ExtractionResult(text: rawContent, extractionMethod: 'inline'));
  }

  @override
  void dispose() {}
}

class ThrowingDocumentExtractor extends DocumentExtractor {
  ThrowingDocumentExtractor()
      : super(
          modelId: 'm',
          localeName: 'en',
          ocrExtractor: FakeOcrExtractor(),
          pdfExtractor: FakePdfExtractor(),
          transcriptionExtractor: FakeTranscriptionExtractor(),
        );

  @override
  Future<Result<ExtractionResult>> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
    String? pickedFilePath,
  }) async {
    return Result.failure('timed out');
  }

  @override
  void dispose() {}
}

/// Extractor that blocks inside [extractText] until [gate] completes and
/// records how many runs reached extraction, so run serialisation (#2334)
/// can be observed: a concurrent run must not start extraction while the
/// first run is still in flight.
class BlockingDocumentExtractor extends DocumentExtractor {
  final Completer<void> gate;
  int calls = 0;

  BlockingDocumentExtractor(this.gate)
      : super(
          modelId: 'm',
          localeName: 'en',
          ocrExtractor: FakeOcrExtractor(),
          pdfExtractor: FakePdfExtractor(),
          transcriptionExtractor: FakeTranscriptionExtractor(),
        );

  @override
  Future<Result<ExtractionResult>> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
    String? pickedFilePath,
  }) async {
    calls++;
    await gate.future;
    return Result.success(ExtractionResult(
      text: 'extracted content',
      extractionMethod: 'fake',
    ));
  }

  @override
  void dispose() {}
}

class FakeChunkedContentProcessor extends ChunkedContentProcessor {
  final ClassificationResult classificationResult;
  bool classifyCalled = false;
  bool summarizeCalled = false;

  FakeChunkedContentProcessor(this.classificationResult)
      : super(llmService: FakeLlmService(), localeName: 'en');

  @override
  Future<ClassificationResult> classifyChunks({
    required List<SourceChunk> chunks,
    required List<String> possibleTopics,
    required String modelId,
    required String subjectId,
  }) async {
    classifyCalled = true;
    return classificationResult;
  }

  @override
  Future<Result<String>> generateConsolidatedSummary({
    required List<SourceChunk> chunks,
    required String modelId,
    String? existingTopicTitle,
  }) async {
    summarizeCalled = true;
    return Result.success('fake summary');
  }

  @override
  List<SourceChunk> splitIntoChunks(String text) => [
        SourceChunk(chunkIndex: 0, text: text),
      ];
}

/// Variant of [FakeChunkedContentProcessor] that performs a real hard-slice
/// split and records the chunks handed to [generateConsolidatedSummary], so
/// the pipeline's oversized-chunk re-split gate can be exercised.
class RecordingChunkedProcessor extends FakeChunkedContentProcessor {
  List<SourceChunk>? seenChunks;

  RecordingChunkedProcessor(super.classificationResult);

  @override
  List<SourceChunk> splitIntoChunks(String text) {
    final out = <SourceChunk>[];
    var start = 0;
    while (start < text.length) {
      final end = (start + ChunkedContentProcessor.maxCharsPerChunk)
          .clamp(0, text.length);
      out.add(
          SourceChunk(chunkIndex: out.length, text: text.substring(start, end)));
      start = end;
    }
    return out;
  }

  @override
  Future<Result<String>> generateConsolidatedSummary({
    required List<SourceChunk> chunks,
    required String modelId,
    String? existingTopicTitle,
  }) async {
    seenChunks = chunks;
    return Result.success('fake summary');
  }
}

/// Variant of [FakeChunkedContentProcessor] that reports a non-zero
/// [failedChunkCount] after [generateQuestionsFromChunks] runs, so the
/// pipeline's partial-failure surfacing can be exercised.
class PartialFailureChunkedProcessor extends FakeChunkedContentProcessor {
  final int failureCount;

  PartialFailureChunkedProcessor(
    super.classificationResult,
    this.failureCount,
  );

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    failedChunkCount = failureCount;
    return [];
  }
}

/// Variant of [FakeChunkedContentProcessor] modelling a mixed two-topic
/// document: chunk 0 is classified Biology, chunk 1 Chemistry, and each
/// chunk yields one question (#2232).
class MixedTopicChunkedProcessor extends FakeChunkedContentProcessor {
  MixedTopicChunkedProcessor()
      : super(ClassificationResult(
          topicId: 'Biology',
          confidence: 0.6,
          chunkTopics: const ['Biology', 'Chemistry'],
        ));

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    return [
      for (final chunk in chunks)
        ChunkQuestionResult(
          chunkIndex: chunk.chunkIndex,
          questionData: {
            'text': 'Question from chunk ${chunk.chunkIndex}',
            'type': 'singleChoice',
            'correctAnswer': 'a',
            'options': ['a', 'b'],
            'explanation': 'explanation ${chunk.chunkIndex}',
          },
        ),
    ];
  }
}

/// Variant whose classification always fails (counting every chunk) and
/// whose consolidated summary fails too unless [summarySucceeds], so the
/// pipeline's total/partial LLM-failure gate can be exercised (#681).
class FailingLlmChunkedProcessor extends FakeChunkedContentProcessor {
  final bool summarySucceeds;

  FailingLlmChunkedProcessor({this.summarySucceeds = false})
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  Future<ClassificationResult> classifyChunks({
    required List<SourceChunk> chunks,
    required List<String> possibleTopics,
    required String modelId,
    required String subjectId,
  }) async {
    failedChunkCount += chunks.length;
    return ClassificationResult(topicId: '', confidence: 0);
  }

  @override
  Future<Result<String>> generateConsolidatedSummary({
    required List<SourceChunk> chunks,
    required String modelId,
    String? existingTopicTitle,
  }) async {
    if (summarySucceeds) return Result.success('fake summary');
    failedChunkCount += chunks.length;
    return Result.failure('simulated LLM failure');
  }
}

/// Variant of [FakeChunkedContentProcessor] whose consolidated-summary call
/// throws, simulating a late-stage failure after the extraction stage has
/// already been saved (#339).
class ThrowingSummaryChunkedProcessor extends FakeChunkedContentProcessor {
  ThrowingSummaryChunkedProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  Future<Result<String>> generateConsolidatedSummary({
    required List<SourceChunk> chunks,
    required String modelId,
    String? existingTopicTitle,
  }) async {
    throw StateError('simulated late-stage summary failure');
  }
}

class FakeSourceRepository extends SourceRepository {
  final Map<String, Source> _store = {};
  String? lastCreatedId;

  FakeSourceRepository() : super();

  @override
  Future<Result<void>> create(Source source) async {
    lastCreatedId = source.id;
    _store[source.id] = source;
    return Result.success(null);
  }

  @override
  Future<Result<void>> save(String key, Source item) async {
    _store[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<List<Source>>> getAll() async =>
      Result.success(_store.values.toList());

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async =>
      Result.success(
        _store.values.where((s) => s.studentId == studentId).toList(),
      );

  @override
  Future<Result<Source?>> get(String key) async =>
      Result.success(_store[key]);

  @override
  Future<Result<void>> delete(String key) async {
    _store.remove(key);
    return Result.success(null);
  }

  Source? getStored(String id) => _store[id];
}

class FailingCreateSourceRepository extends FakeSourceRepository {
  @override
  Future<Result<void>> create(Source source) async =>
      Result.failure('simulated create failure');
}

class FailingSaveSourceRepository extends FakeSourceRepository {
  @override
  Future<Result<void>> save(String key, Source item) async =>
      Result.failure('simulated save failure');
}

/// Fails only saves of sources already marked "failed", so the
/// extraction-failure persistence branch can be exercised in isolation.
class FailFailedStatusSaveSourceRepository extends FakeSourceRepository {
  @override
  Future<Result<void>> save(String key, Source item) async {
    if (item.processingStatus == ProcessingStatus.failed.name) {
      return Result.failure('simulated failed-status save failure');
    }
    return super.save(key, item);
  }
}

/// Source repository whose read fails, to verify the duplicate check surfaces
/// the failure instead of treating it as "no duplicate" (#1313).
class FailingGetAllSourceRepository extends FakeSourceRepository {
  @override
  Future<Result<List<Source>>> getAll() async =>
      Result.failure('simulated read failure');
}

/// Fails only the final "completed"-status save so the completion gate can be
/// exercised in isolation; every intermediate stage save still succeeds.
class FailCompletedSaveSourceRepository extends FakeSourceRepository {
  @override
  Future<Result<void>> save(String key, Source item) async {
    if (item.processingStatus == ProcessingStatus.completed.name) {
      return Result.failure('simulated final save failure');
    }
    return super.save(key, item);
  }
}

/// Fails only the save that records generated question ids on the source,
/// i.e. the post-generation save (#2231); every other stage save succeeds.
class FailQuestionIdsSaveSourceRepository extends FakeSourceRepository {
  @override
  Future<Result<void>> save(String key, Source item) async {
    if (item.generatedQuestionIds.isNotEmpty) {
      return Result.failure('simulated question-ids save failure');
    }
    return super.save(key, item);
  }
}

class FakeTopicRepository extends TopicRepository {
  final List<Topic> _topics;
  FakeTopicRepository(this._topics) : super();

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(_topics);

  @override
  Future<Result<void>> create(Topic topic) async => Result.success(null);
}

/// TopicRepository that actually stores created topics so syllabus
/// dedupe can be asserted across repeated runs.
class StoringTopicRepository extends FakeTopicRepository {
  final List<Topic> stored = [];

  StoringTopicRepository() : super([]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Topic topic) async {
    stored.add(topic);
    return Result.success(null);
  }

  @override
  Future<Result<List<Topic>>> getAll() async =>
      Result.success(List.of(stored));
}

/// SubjectRepository whose topic links always fail, to verify the pipeline
/// does not report topics that were created but never linked.
class FailingLinkSubjectRepository extends SubjectRepository {
  FailingLinkSubjectRepository() : super();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> addTopicToSubject(
    String subjectId,
    String topicId,
  ) async =>
      Result.failure('simulated subject link failure');
}

/// SubjectRepository that records linked topic ids in memory, so syllabus
/// extraction tests can assert links without Hive adapters.
class RecordingSubjectRepository extends SubjectRepository {
  RecordingSubjectRepository() : super();

  final List<String> linkedTopicIds = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> addTopicToSubject(
    String subjectId,
    String topicId,
  ) async {
    linkedTopicIds.add(topicId);
    return Result.success(null);
  }
}

/// SubjectRepository that records topic links and succeeds.
class RecordingLinkSubjectRepository extends SubjectRepository {
  RecordingLinkSubjectRepository() : super();

  final List<(String subjectId, String topicId)> links = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> addTopicToSubject(
    String subjectId,
    String topicId,
  ) async {
    links.add((subjectId, topicId));
    return Result.success(null);
  }
}

/// TopicRepository whose writes always fail, to verify the pipeline does
/// not link or return topic ids that were never persisted.
class FailingCreateTopicRepository extends FakeTopicRepository {
  FailingCreateTopicRepository() : super([]);

  @override
  Future<Result<void>> create(Topic topic) async =>
      Result.failure('simulated topic create failure');
}

/// Failing topic store that needs no Hive box, for the syllabus extraction
/// tests: every create fails, so a listed topic can never be persisted.
class FailingSyllabusTopicRepository extends FakeTopicRepository {
  FailingSyllabusTopicRepository() : super([]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Topic topic) async =>
      Result.failure('simulated topic create failure');
}

class FakeQuestionRepository extends QuestionRepository {
  FakeQuestionRepository() : super();
  @override
  Future<Result<void>> create(Question question) async => Result.success(null);
  @override
  Future<Result<void>> delete(String key) async => Result.success(null);
}

/// QuestionRepository whose deletes always fail, to verify the
/// pipeline propagates stale-question deletion failures instead of
/// silently keeping the old questions linked to the source.
class FailingDeleteQuestionRepository extends FakeQuestionRepository {
  final List<String> deletedKeys = [];

  @override
  Future<Result<void>> delete(String key) async {
    deletedKeys.add(key);
    return Result.failure('simulated question delete failure');
  }
}

/// QuestionRepository that records every deleted key so tests can
/// assert stale questions are removed before regeneration.
class RecordingQuestionRepository extends FakeQuestionRepository {
  final List<String> deletedKeys = [];

  @override
  Future<Result<void>> delete(String key) async {
    deletedKeys.add(key);
    return super.delete(key);
  }
}

/// QuestionRepository whose creates always fail, to verify generated
/// questions are surfaced instead of silently dropped (#826).
class FailingCreateQuestionRepository extends FakeQuestionRepository {
  int attempts = 0;

  @override
  Future<Result<void>> create(Question question) async {
    attempts++;
    return Result.failure('simulated question save failure');
  }
}

/// QuestionRepository that fails only the first [failures] creates, so
/// partial-save surfacing can be exercised (#826).
class FlakyCreateQuestionRepository extends FakeQuestionRepository {
  final int failures;
  int attempts = 0;

  FlakyCreateQuestionRepository(this.failures);

  @override
  Future<Result<void>> create(Question question) async {
    attempts++;
    if (attempts <= failures) {
      return Result.failure('simulated question save failure');
    }
    return Result.success(null);
  }
}

/// LessonAgentService stub returning a configurable lesson (or a failure
/// Result when null) from `generateLessonFromSource` (#825, #2743).
class FakeLessonAgentService extends LessonAgentService {
  final Lesson? lessonToReturn;
  int generateFromSourceCalls = 0;
  String? lastSourceContent;

  FakeLessonAgentService(this.lessonToReturn)
      : super(
          llmService: FakeLlmService(),
          modelId: 'm',
          lessonRepository: LessonRepository(),
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
        );

  @override
  Future<Result<Lesson>> generateLessonFromSource({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    required String localeName,
    String feature = 'lesson_agent',
    String? taskType,
    String sourceId = '',
  }) async {
    generateFromSourceCalls++;
    lastSourceContent = sourceContent;
    final lesson = lessonToReturn;
    return lesson == null
        ? Result.failure('simulated lesson generation failure')
        : Result.success(lesson);
  }
}

/// SlideDeckGenerator stub returning a configurable [Result] (#1901,#1849)
/// and recording the topic it was last asked to render (#1095).
class FakeSlideDeckGenerator extends SlideDeckGenerator {
  final Result<List<Lesson>> resultToReturn;
  int calls = 0;
  String? lastTopicId;
  String? lastSourceContent;

  FakeSlideDeckGenerator(this.resultToReturn)
      : super(
          llmService: FakeLlmService(),
          modelId: 'm',
          lessonRepository: LessonRepository(),
        );

  @override
  Future<Result<List<Lesson>>> generateSlideDeck({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    required String localeName,
    SlideDeckStyle style = SlideDeckStyle.detailed,
  }) async {
    calls++;
    lastTopicId = topicId;
    lastSourceContent = sourceContent;
    return resultToReturn;
  }
}

/// FlashcardGenerator stub returning a configurable [Result] (#1901,#1849).
class FakeFlashcardGenerator extends FlashcardGenerator {
  final Result<List<Flashcard>> resultToReturn;
  String? input;
  int calls = 0;

  FakeFlashcardGenerator(this.resultToReturn)
      : super(
          llmService: FakeLlmService(),
          flashcardRepository: FlashcardRepository(),
        );

  @override
  Future<Result<List<Flashcard>>> generateFlashcards({
    required String content,
    required String sourceId,
    required String topicId,
    required String subjectId,
    required String modelId,
    String localeName = 'en',
    int maxCards = 20,
    int maxContentChars = 8000,
  }) async {
    input = content;
    calls++;
    return resultToReturn;
  }
}

/// Chunked processor whose per-chunk question generation returns two valid
/// questions, exercising the chunked question-save path (#826).
class ChunkedQuestionsProcessor extends FakeChunkedContentProcessor {
  ChunkedQuestionsProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    return [
      for (var i = 0; i < 2; i++)
        ChunkQuestionResult(
          chunkIndex: i,
          questionData: {
            'text': 'Chunked question $i',
            'type': 'singleChoice',
            'correctAnswer': 'a',
            'options': ['a', 'b'],
            'explanation': 'explanation $i',
          },
        ),
    ];
  }
}

/// Chunked processor for multi-topic syllabus attribution (#3502): splits
/// the text into the given chunks, answers the per-chunk classification with
/// [chunkTopics] and returns one valid question per chunk.
class MultiTopicChunkedProcessor extends FakeChunkedContentProcessor {
  final List<SourceChunk> chunksToReturn;
  final List<String> chunkTopics;

  MultiTopicChunkedProcessor({
    required this.chunksToReturn,
    required this.chunkTopics,
  }) : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  List<SourceChunk> splitIntoChunks(String text) => chunksToReturn;

  @override
  Future<ClassificationResult> classifyChunks({
    required List<SourceChunk> chunks,
    required List<String> possibleTopics,
    required String modelId,
    required String subjectId,
  }) async {
    classifyCalled = true;
    return ClassificationResult(
      topicId: '',
      confidence: 0,
      chunkTopics: chunkTopics,
    );
  }

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    return [
      for (final chunk in chunks)
        ChunkQuestionResult(
          chunkIndex: chunk.chunkIndex,
          questionData: {
            'text': 'Question for chunk ${chunk.chunkIndex}',
            'type': 'singleChoice',
            'correctAnswer': 'a',
            'options': ['a', 'b'],
            'explanation': 'explanation ${chunk.chunkIndex}',
          },
        ),
    ];
  }
}

/// Chunked processor that requests cancellation mid-generation (via
/// [onGenerateQuestions], wired to `ContentPipeline.cancel`) and returns
/// only a partial first batch, exercising the cancel-before-save gate
/// (#1770).
class CancellingChunkedQuestionsProcessor extends FakeChunkedContentProcessor {
  void Function()? onGenerateQuestions;

  CancellingChunkedQuestionsProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  // Reprocessing reuses stored text (#3335), so the pipeline derives chunks
  // from the text itself; force two chunks to exercise the chunked
  // generation path where cancellation happens.
  @override
  List<SourceChunk> splitIntoChunks(String text) => [
        SourceChunk(chunkIndex: 0, text: text),
        SourceChunk(chunkIndex: 1, text: text),
      ];

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    onGenerateQuestions?.call();
    return [
      for (var i = 0; i < 2; i++)
        ChunkQuestionResult(
          chunkIndex: i,
          questionData: {
            'text': 'Partial chunked question $i',
            'type': 'singleChoice',
            'correctAnswer': 'a',
            'options': ['a', 'b'],
            'explanation': 'explanation $i',
          },
        ),
    ];
  }
}

/// Chunked processor returning an invalid then a valid question with the
/// same normalized text (#1903): the invalid first occurrence (too few
/// options) must not block the valid second one as a "duplicate".
class InvalidThenValidQuestionsProcessor extends FakeChunkedContentProcessor {
  InvalidThenValidQuestionsProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    return [
      ChunkQuestionResult(
        chunkIndex: 0,
        questionData: {
          'text': 'Same Question?',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a'],
          'explanation': 'too few options',
        },
      ),
      ChunkQuestionResult(
        chunkIndex: 1,
        questionData: {
          'text': '  same question?  ',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
          'explanation': 'valid now',
        },
      ),
      // A genuinely valid duplicate after the persisted one is dropped.
      ChunkQuestionResult(
        chunkIndex: 1,
        questionData: {
          'text': 'SAME QUESTION?',
          'type': 'singleChoice',
          'correctAnswer': 'b',
          'options': ['a', 'b'],
          'explanation': 'duplicate of persisted',
        },
      ),
    ];
  }
}

/// Chunked processor that mixes a malformed item between valid ones (#1389):
/// one badly typed item must be skipped without aborting the loop, and a
/// coercible one must be salvaged.
class MalformedThenValidQuestionsProcessor extends FakeChunkedContentProcessor {
  MalformedThenValidQuestionsProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    return [
      ChunkQuestionResult(
        chunkIndex: 0,
        questionData: {
          'text': 'First valid question',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
          'explanation': 'because a',
        },
      ),
      // Malformed: every field is the wrong type. Coercion yields an empty
      // text and no options, so the validator skips it - it must not throw.
      ChunkQuestionResult(
        chunkIndex: 1,
        questionData: {
          'text': 42,
          'type': ['not', 'a', 'string'],
          'options': 'not-a-list',
          'correctAnswer': {'nested': true},
          'acceptableAnswers': [1, 2],
          'explanation': 42,
        },
      ),
      // Salvageable: non-canonical but coercible field types.
      ChunkQuestionResult(
        chunkIndex: 2,
        questionData: {
          'text': 'Second valid question',
          'type': 'singleChoice',
          'correctAnswer': 1,
          'options': [1, 2],
          'acceptableAnswers': [1],
          'explanation': {'why': 'object'},
        },
      ),
    ];
  }
}

/// QuestionRepository whose second create throws (#1389): the ids of
/// questions persisted before the throw must be kept and linked, never
/// regenerated as a duplicate set.
class ThrowingCreateQuestionRepository extends FakeQuestionRepository {
  final List<String> createdIds = [];
  int attempts = 0;

  @override
  Future<Result<void>> create(Question question) async {
    attempts++;
    if (attempts == 2) throw StateError('simulated storage failure');
    createdIds.add(question.id);
    return Result.success(null);
  }
}

/// QuestionRepository that records every created question so tests can
/// assert how many questions were actually persisted to the bank.
class CountingQuestionRepository extends FakeQuestionRepository {
  final List<Question> createdQuestions = [];

  @override
  Future<Result<void>> create(Question question) async {
    createdQuestions.add(question);
    return super.create(question);
  }
}

/// QuestionRepository that tracks the persisted bank and records deletes so
/// tests can assert rollback after a failed post-generation source save
/// (#2231).
class BankTrackingQuestionRepository extends FakeQuestionRepository {
  final Set<String> bank = {};
  final List<String> deletedKeys = [];

  @override
  Future<Result<void>> create(Question question) async {
    bank.add(question.id);
    return super.create(question);
  }

  @override
  Future<Result<void>> delete(String key) async {
    deletedKeys.add(key);
    bank.remove(key);
    return super.delete(key);
  }
}

/// QuestionRepository that actually stores created questions (so the
/// pipeline validating stage can re-read them, #2746) and can corrupt the
/// answer key on persist to simulate an invalid persisted question.
class StoringQuestionRepository extends FakeQuestionRepository {
  final Map<String, Question> stored = {};
  bool corruptAllKeysOnCreate = false;
  final Set<String> corruptKeyTexts = {};

  /// Stores created questions as human-approved and key-verified, to prove
  /// the validating stage never downgrades reviewed keys (#3309).
  bool approveOnCreate = false;

  @override
  Future<Result<void>> create(Question question) async {
    var toStore = question;
    if (corruptAllKeysOnCreate || corruptKeyTexts.contains(question.text)) {
      toStore = question.copyWith(
        markscheme: Markscheme(
          questionId: question.id,
          correctAnswer: '',
          acceptableAnswers: const [],
          explanation: question.markscheme?.explanation,
        ),
      );
    }
    if (approveOnCreate) {
      toStore = toStore.copyWith(
        validationStatus: ValidationStatus.approved,
        answerVerification: AnswerVerification.verified,
        verificationSource: VerificationSource.humanReview,
      );
    }
    stored[question.id] = toStore;
    return Result.success(null);
  }

  @override
  Future<Result<Question?>> get(String key) async =>
      Result.success(stored[key]);

  @override
  Future<Result<void>> setValidationStatus(
    String questionId,
    ValidationStatus status, {
    AnswerVerification? answerVerification,
    VerificationSource? verificationSource,
  }) async {
    final question = stored[questionId];
    if (question == null) return Result.failure('Question_not_found');
    stored[questionId] = question.copyWith(
      validationStatus: status,
      answerVerification: answerVerification,
      verificationSource: verificationSource,
      updatedAt: DateTime.now(),
    );
    return Result.success(null);
  }
}

class FakeWebScraper extends WebScraper {
  final Result<ScrapedPage> pageResult;
  FakeWebScraper(this.pageResult) : super();

  @override
  Future<Result<ScrapedPage>> fetchPageContent(String url) async => pageResult;

  @override
  void dispose() {}
}

/// Stub semantic index whose ingest-time indexing can fail or throw, to
/// prove pipeline indexing is best-effort (never fails the upload).
class StubSemanticChunkIndex extends SemanticChunkIndex {
  final Result<int>? stubResult;
  final Object? stubError;
  int calls = 0;

  StubSemanticChunkIndex({this.stubResult, this.stubError});

  @override
  Future<Result<int>> indexSourceChunks(
    Source source, {
    String? embeddingModelId,
  }) async {
    calls++;
    final error = stubError;
    if (error != null) throw error;
    return stubResult ?? Result.success(0);
  }
}

/// File-access fake for the content-hash seam (#3402): records the metadata
/// stat and every chunk the pipeline pulls, so tests can prove the size
/// ceiling is checked before any byte is read and that accepted files are
/// hashed from a streamed read instead of a whole-file buffer.
class CountingFileReader extends ContentHashFileReader {
  CountingFileReader({
    required this.fileLength,
    this.chunks = const [],
    this.lengthError,
    this.readError,
  });

  final int fileLength;
  final List<List<int>> chunks;
  final Object? lengthError;
  final Object? readError;

  int lengthCalls = 0;
  int openReadCalls = 0;
  int bytesRead = 0;
  final List<int> servedChunkSizes = <int>[];

  @override
  Future<int> length(String path) async {
    lengthCalls++;
    if (lengthError != null) throw lengthError!;
    return fileLength;
  }

  @override
  Stream<List<int>> openRead(String path) async* {
    openReadCalls++;
    for (final chunk in chunks) {
      servedChunkSizes.add(chunk.length);
      bytesRead += chunk.length;
      yield chunk;
    }
    if (readError != null) throw readError!;
  }
}

ContentPipeline buildPipeline({
  required DocumentExtractor docExtractor,
  required FakeChunkedContentProcessor chunked,
  required FakeSourceRepository sourceRepo,
  required FakeTopicRepository topicRepo,
  required FakeWebScraper webScraper,
  QuestionRepository? questionRepository,
  SubjectRepository? subjectRepository,
  SemanticChunkIndex? semanticIndex,
  LessonAgentService? lessonAgentService,
  SlideDeckGenerator? slideDeckGenerator,
  FlashcardGenerator? flashcardGenerator,
  ContentHashFileReader? contentHashFileReader,
  LlmService? llmService,
  String localeName = 'en',
  Future<Directory> Function()? sourceFilesDirectory,
}) {
  return ContentPipeline(
    llmService: llmService ?? QuestionAnsweringLlmService(),
    sourceRepository: sourceRepo,
    topicRepository: topicRepo,
    questionRepository: questionRepository ?? FakeQuestionRepository(),
    subjectRepository: subjectRepository,
    lessonAgentService: lessonAgentService,
    slideDeckGenerator: slideDeckGenerator,
    flashcardGenerator: flashcardGenerator,
    documentExtractor: docExtractor,
    webScraper: webScraper,
    chunkedProcessor: chunked,
    contentHashFileReader: contentHashFileReader,
    transcriptionModelId: 'm',
    localeName: localeName,
    semanticIndex: semanticIndex,
    sourceFilesDirectory: sourceFilesDirectory,
  );
}

/// Full-pipeline harness proven by the routes-extraction test, with a stub
/// semantic index wired for best-effort ingest-time indexing assertions.
ContentPipeline _fullPipelineWithStubIndex(StubSemanticChunkIndex stub) {
  final topic = Topic(
    id: 'topic-1',
    subjectId: '',
    title: 'Biology',
    description: '',
    syllabusText: '',
  );
  return buildPipeline(
    docExtractor: FakeDocumentExtractor(ExtractionResult(
      text: 'extracted text',
      extractionMethod: 'pdf_text_direct',
      chunks: [SourceChunk(chunkIndex: 0, text: 'chunk one text')],
    )),
    chunked: FakeChunkedContentProcessor(
      ClassificationResult(topicId: 'Biology', confidence: 1.0),
    ),
    sourceRepo: FakeSourceRepository(),
    topicRepo: FakeTopicRepository([topic]),
    webScraper: FakeWebScraper(
      Result.success(ScrapedPage(
        content: '',
        metadata: const PageMetadata(),
      )),
    ),
    semanticIndex: stub,
  );
}

/// Rejects any syllabus prompt above a small model's context (#4231).
class BoundedSyllabusLlmService extends FakeLlmService {
  int syllabusCalls = 0;

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    if (!message.startsWith('Extract a list of topic names')) {
      return Result.success(response);
    }
    if (message.length > 8000) return Result.failure('context length exceeded');
    syllabusCalls++;
    return Result.success(jsonEncode(['Unit $syllabusCalls', 'shared topic']));
  }
}

class WindowingChunkedProcessor extends FakeChunkedContentProcessor {
  WindowingChunkedProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  List<SourceChunk> splitIntoChunks(String text) => [
        for (var i = 0; i < text.length; i += 3000)
          SourceChunk(
            chunkIndex: i ~/ 3000,
            text: text.substring(
                i, i + 3000 > text.length ? text.length : i + 3000),
          ),
      ];
}

class FailingReadTopicRepository extends StoringTopicRepository {
  @override
  Future<Result<List<Topic>>> getAll() async =>
      Result.failure('topic box unreadable');
}

void main() {
  /// Pipeline for the duplicate-detection tests: no extraction is involved
  /// in `processUpload`, so the collaborators are inert fakes.
  ContentPipeline uploadPipeline(
    FakeSourceRepository sourceRepo, {
    Future<Directory> Function()? sourceFilesDirectory,
  }) =>
      buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        sourceFilesDirectory: sourceFilesDirectory,
      );

  group('ContentPipeline local file trust (#3496)', () {
    ContentPipeline trustPipeline(
      FakeSourceRepository sourceRepo,
      FakeDocumentExtractor docExtractor,
    ) =>
        buildPipeline(
          docExtractor: docExtractor,
          chunked: FakeChunkedContentProcessor(
            ClassificationResult(topicId: '', confidence: 0),
          ),
          sourceRepo: sourceRepo,
          topicRepo: FakeTopicRepository([]),
          webScraper: FakeWebScraper(
            Result.success(ScrapedPage(
              content: '',
              metadata: const PageMetadata(),
            )),
          ),
        );

    test('processUpload rejects a pasted file:// content without a source',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = trustPipeline(
        sourceRepo,
        FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x')),
      );

      final result = await pipeline.processUpload(
        title: 'Pasted path',
        content: 'file:///etc/passwd',
        type: SourceType.document,
        studentId: 's1',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, untrustedLocalFileUriMessage);
      expect(sourceRepo.lastCreatedId, isNull);
      expect((await sourceRepo.getAll()).data, isEmpty);
    });

    test('processFullPipeline rejects a pasted file:// content before extraction',
        () async {
      final sourceRepo = FakeSourceRepository();
      final docExtractor =
          FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'));
      final pipeline = trustPipeline(sourceRepo, docExtractor);

      final result = await pipeline.processFullPipeline(
        title: 'Pasted path',
        content: 'file:///etc/passwd',
        type: SourceType.document,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, untrustedLocalFileUriMessage);
      expect(docExtractor.extractTextCalled, isFalse);
      expect(sourceRepo.lastCreatedId, isNull);
    });

    test('a picked file:// path still reaches extraction', () async {
      final dir = Directory.systemTemp.createTempSync('cp_trust_3496');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/notes.txt')
        ..writeAsStringSync('picked notes');
      final sourceRepo = FakeSourceRepository();
      final docExtractor = FakeDocumentExtractor(
        ExtractionResult(text: 'picked notes', extractionMethod: 'direct'),
      );
      final pipeline = trustPipeline(sourceRepo, docExtractor);

      final result = await pipeline.processFullPipeline(
        title: 'Picked file',
        content: 'file://${file.path}',
        type: SourceType.lectureNotes,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        pickedFilePath: file.path,
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(docExtractor.extractTextCalled, isTrue);
    });
  });

  group('ContentPipeline.processUpload', () {
    test('persists the source and returns success', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processUpload(
        title: 'T',
        content: 'hello world content',
        type: SourceType.pdf,
        studentId: 's1',
      );

      expect(result.isSuccess, isTrue);
      final src = result.data!;
      expect(src.id, isNotEmpty);
      expect(sourceRepo.getStored(src.id), isNotNull);
    });

    test('best-effort chunk indexing failure does not fail the pipeline',
        () async {
      final stub = StubSemanticChunkIndex(
        stubResult: Result.failure('embed unavailable'),
      );
      final pipeline = _fullPipelineWithStubIndex(stub);

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isSuccess, isTrue);
      expect(stub.calls, 1);
    });

    test('throwing chunk indexing does not fail the pipeline', () async {
      final stub = StubSemanticChunkIndex(
        stubError: StateError('index exploded'),
      );
      final pipeline = _fullPipelineWithStubIndex(stub);

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isSuccess, isTrue);
      expect(stub.calls, 1);
    });

    test('returns failure when source creation fails', () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FailingCreateSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processUpload(
        title: 'T',
        content: 'hello world content',
        type: SourceType.pdf,
        studentId: 's1',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated create failure');
    });

    test('detects duplicates by content hash', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final first = await pipeline.processUpload(
        title: 'T',
        content: 'dup content',
        type: SourceType.pdf,
        studentId: 's1',
      );
      expect(first.isSuccess, isTrue);
      // A pending source is not a duplicate yet: only a completed source
      // blocks re-upload (#343). Mark the first upload completed, then the
      // same content must be rejected.
      final stored = sourceRepo.getStored(first.data!.id)!;
      await sourceRepo.save(
        stored.id,
        stored.copyWith(
          processingStatus: ProcessingStatus.completed.name,
        ),
      );

      final second = await pipeline.processUpload(
        title: 'T2',
        content: 'dup content',
        type: SourceType.pdf,
        studentId: 's1',
      );
      expect(second.isFailure, isTrue);
      expect(second.error, contains('DUPLICATE'));
    });

    test('persists scraped page metadata into extractionMeta (#2483)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processUpload(
        title: 'T',
        content: 'page content',
        type: SourceType.externalResource,
        studentId: 's1',
        sourceUrl: 'https://example.com/page',
        pageMetadata: const PageMetadata(
          title: 'Page Title',
          author: 'An Author',
          canonicalUrl: 'https://example.com/page',
        ),
      );

      expect(result.isSuccess, isTrue);
      final meta =
          jsonDecode(result.data!.extractionMeta) as Map<String, dynamic>;
      final page = meta[ContentPipeline.pageMetadataKey] as Map<String, dynamic>;
      expect(page['title'], 'Page Title');
      expect(page['author'], 'An Author');
      expect(page['canonicalUrl'], 'https://example.com/page');
    });

    test('detects duplicates by canonical URL across URL variants (#2483)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final first = await pipeline.processUpload(
        title: 'First',
        content: 'first content',
        type: SourceType.externalResource,
        studentId: 's1',
        sourceUrl: 'https://example.com/article?id=1',
        pageMetadata: const PageMetadata(
          canonicalUrl: 'https://example.com/article',
        ),
      );
      expect(first.isSuccess, isTrue);
      // Only a completed source is a duplicate (#343); the first upload is
      // pending until downstream processing completes it.
      final storedFirst = sourceRepo.getStored(first.data!.id)!;
      await sourceRepo.save(
        storedFirst.id,
        storedFirst.copyWith(
          processingStatus: ProcessingStatus.completed.name,
        ),
      );

      // Different content hash, same canonical page: the trailing slash and
      // query string must not hide the duplicate.
      final second = await pipeline.processUpload(
        title: 'Second',
        content: 'second content',
        type: SourceType.externalResource,
        studentId: 's1',
        sourceUrl: 'https://example.com/article/',
        pageMetadata: const PageMetadata(
          canonicalUrl: 'https://example.com/article',
        ),
      );
      expect(second.isFailure, isTrue);
      expect(second.error, contains('DUPLICATE'));
    });

    test('canonical duplicate check is student-scoped (#2483)', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final first = await pipeline.processUpload(
        title: 'A page',
        content: 'student a content',
        type: SourceType.externalResource,
        studentId: 's1',
        sourceUrl: 'https://example.com/shared',
        pageMetadata: const PageMetadata(
          canonicalUrl: 'https://example.com/shared',
        ),
      );
      expect(first.isSuccess, isTrue);
      final storedFirst = sourceRepo.getStored(first.data!.id)!;
      await sourceRepo.save(
        storedFirst.id,
        storedFirst.copyWith(
          processingStatus: ProcessingStatus.completed.name,
        ),
      );

      // Every student shares one Hive box: student B's upload of the same
      // page must not be rejected as A's duplicate, nor leak A's title.
      final second = await pipeline.processUpload(
        title: 'B page',
        content: 'student b content',
        type: SourceType.externalResource,
        studentId: 's2',
        sourceUrl: 'https://example.com/shared',
        pageMetadata: const PageMetadata(
          canonicalUrl: 'https://example.com/shared',
        ),
      );
      expect(second.isSuccess, isTrue);
      expect(second.data!.studentId, 's2');
      expect(second.data!.id, isNot(first.data!.id));
    });

    test('canonical duplicate check allows retry after a failed attempt',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final first = await pipeline.processUpload(
        title: 'T',
        content: 'retry page content',
        type: SourceType.externalResource,
        studentId: 's1',
        sourceUrl: 'https://example.com/retry',
        pageMetadata: const PageMetadata(
          canonicalUrl: 'https://example.com/retry',
        ),
      );
      expect(first.isSuccess, isTrue);
      final storedFirst = sourceRepo.getStored(first.data!.id)!;
      await sourceRepo.save(
        storedFirst.id,
        storedFirst.copyWith(
          processingStatus: ProcessingStatus.failed.name,
        ),
      );

      // The first attempt failed downstream: retrying the same page must
      // not be rejected as a duplicate of the failed attempt (#343).
      final second = await pipeline.processUpload(
        title: 'T2',
        content: 'retry page content',
        type: SourceType.externalResource,
        studentId: 's1',
        sourceUrl: 'https://example.com/retry',
        pageMetadata: const PageMetadata(
          canonicalUrl: 'https://example.com/retry',
        ),
      );
      expect(second.isSuccess, isTrue);
    });

    test('allows re-upload after a failed attempt', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final first = await pipeline.processUpload(
        title: 'T',
        content: 'retry content',
        type: SourceType.pdf,
        studentId: 's1',
      );
      expect(first.isSuccess, isTrue);
      // The first attempt failed downstream: re-uploading the same file
      // must not be rejected as DUPLICATE (#343).
      final stored = sourceRepo.getStored(first.data!.id)!;
      await sourceRepo.save(
        stored.id,
        stored.copyWith(processingStatus: ProcessingStatus.failed.name),
      );

      final second = await pipeline.processUpload(
        title: 'T2',
        content: 'retry content',
        type: SourceType.pdf,
        studentId: 's1',
      );
      expect(second.isSuccess, isTrue);
    });

    test('dedupes identical file bytes under a different path (#1313)',
        () async {
      final dir = Directory.systemTemp.createTempSync('cp_dedupe');
      addTearDown(() => dir.deleteSync(recursive: true));
      final first = File('${dir.path}/first.pdf')..writeAsBytesSync([1, 2, 3]);
      final second = File('${dir.path}/second.pdf')..writeAsBytesSync([1, 2, 3]);
      final sourceRepo = FakeSourceRepository();
      // #2471: real picked files are copied into app-owned storage first.
      final storeDir = Directory.systemTemp.createTempSync('cp_store');
      addTearDown(() => storeDir.deleteSync(recursive: true));
      final pipeline = uploadPipeline(
        sourceRepo,
        sourceFilesDirectory: () async => storeDir,
      );

      final firstResult = await pipeline.processUpload(
        title: 'First',
        content: 'file://${first.path}',
        pickedFilePath: first.path,
        type: SourceType.pdf,
        studentId: 's1',
      );
      expect(firstResult.isSuccess, isTrue);
      // Only a completed source blocks re-upload (#343).
      final stored = sourceRepo.getStored(firstResult.data!.id)!;
      await sourceRepo.save(
        stored.id,
        stored.copyWith(processingStatus: ProcessingStatus.completed.name),
      );

      final secondResult = await pipeline.processUpload(
        title: 'Second',
        content: 'file://${second.path}',
        pickedFilePath: second.path,
        type: SourceType.pdf,
        studentId: 's1',
      );
      expect(secondResult.isFailure, isTrue);
      expect(secondResult.error, contains('DUPLICATE'));
    });

    test('changed file bytes at the same path are not a duplicate (#1313)',
        () async {
      final dir = Directory.systemTemp.createTempSync('cp_dedupe');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/note.txt')
        ..writeAsStringSync('first version');
      final storeDir = Directory.systemTemp.createTempSync('cp_store');
      addTearDown(() => storeDir.deleteSync(recursive: true));
      final pipeline = uploadPipeline(
        FakeSourceRepository(),
        sourceFilesDirectory: () async => storeDir,
      );

      final firstResult = await pipeline.processUpload(
        title: 'First',
        content: 'file://${file.path}',
        pickedFilePath: file.path,
        type: SourceType.document,
        studentId: 's1',
      );
      expect(firstResult.isSuccess, isTrue);

      file.writeAsStringSync('second version');
      final secondResult = await pipeline.processUpload(
        title: 'Second',
        content: 'file://${file.path}',
        pickedFilePath: file.path,
        type: SourceType.document,
        studentId: 's1',
      );
      expect(
        secondResult.isSuccess,
        isTrue,
        reason: 'the file changed, so it is not a duplicate of the old source',
      );
    });

    test('duplicate detection is scoped to the student (#1313)', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = uploadPipeline(sourceRepo);

      final studentA = await pipeline.processUpload(
        title: 'A source',
        content: 'shared content',
        type: SourceType.pdf,
        studentId: 'student-a',
      );
      expect(studentA.isSuccess, isTrue);
      // Only a completed source blocks re-upload (#343).
      final storedA = sourceRepo.getStored(studentA.data!.id)!;
      await sourceRepo.save(
        storedA.id,
        storedA.copyWith(processingStatus: ProcessingStatus.completed.name),
      );

      final studentB = await pipeline.processUpload(
        title: 'B source',
        content: 'shared content',
        type: SourceType.pdf,
        studentId: 'student-b',
      );
      expect(
        studentB.isSuccess,
        isTrue,
        reason: "another student's source must not block this upload",
      );

      final studentAAgain = await pipeline.processUpload(
        title: 'A again',
        content: 'shared content',
        type: SourceType.pdf,
        studentId: 'student-a',
      );
      expect(studentAAgain.isFailure, isTrue);
      expect(studentAAgain.error, contains('DUPLICATE:${studentA.data!.id}:'));
      expect(studentAAgain.error, isNot(contains(studentB.data!.id)));
    });

    test('a source read failure is surfaced, not treated as no duplicate '
        '(#1313)', () async {
      final sourceRepo = FailingGetAllSourceRepository();
      final pipeline = uploadPipeline(sourceRepo);

      final result = await pipeline.processUpload(
        title: 'T',
        content: 'content',
        type: SourceType.pdf,
        studentId: 's1',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated read failure'));
      // Fail closed (#579 architect): an unreadable dedupe index must abort
      // the ingest, never persist a source as if "no duplicates".
      expect(sourceRepo.lastCreatedId, isNull);
    });
  });

  group('ContentPipeline content hashing (#3402)', () {
    ContentPipeline hashingPipeline({
      required FakeSourceRepository sourceRepo,
      required CountingFileReader reader,
      int maxInputBytes = 1024,
    }) =>
        buildPipeline(
          docExtractor: FakeDocumentExtractor(
            ExtractionResult(text: '', extractionMethod: 'x'),
            maxInputBytes: maxInputBytes,
          ),
          chunked: FakeChunkedContentProcessor(
            ClassificationResult(topicId: '', confidence: 0),
          ),
          sourceRepo: sourceRepo,
          topicRepo: FakeTopicRepository([]),
          webScraper: FakeWebScraper(
            Result.success(ScrapedPage(
              content: '',
              metadata: const PageMetadata(),
            )),
          ),
          contentHashFileReader: reader,
        );

    test('an oversized file is not read for hashing; the URI hash is used',
        () async {
      final sourceRepo = FakeSourceRepository();
      final reader = CountingFileReader(fileLength: 4096);
      final pipeline =
          hashingPipeline(sourceRepo: sourceRepo, reader: reader);
      const uri = 'file:///virtual/big-video.mp4';

      final result = await pipeline.processUpload(
        title: 'Big',
        content: uri,
        pickedFilePath: '/virtual/big-video.mp4',
        type: SourceType.externalResource,
        studentId: 's1',
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(reader.lengthCalls, 1,
          reason: 'the ceiling comes from a metadata stat');
      expect(reader.openReadCalls, 0, reason: 'no bytes may be read');
      expect(reader.bytesRead, 0);
      expect(
        sourceRepo.getStored(result.data!.id)!.contentHash,
        sha256.convert(utf8.encode(uri)).toString(),
      );
    });

    test('an accepted file is hashed from streamed chunk reads', () async {
      final bytes = List<int>.generate(64 * 1024, (i) => i % 251);
      final chunks = <List<int>>[
        for (var start = 0; start < bytes.length; start += 4096)
          bytes.sublist(
            start,
            start + 4096 > bytes.length ? bytes.length : start + 4096,
          ),
      ];
      final sourceRepo = FakeSourceRepository();
      final reader =
          CountingFileReader(fileLength: bytes.length, chunks: chunks);
      final pipeline = hashingPipeline(
        sourceRepo: sourceRepo,
        reader: reader,
        maxInputBytes: 128 * 1024,
      );

      final result = await pipeline.processUpload(
        title: 'Large',
        content: 'file:///virtual/large.pdf',
        pickedFilePath: '/virtual/large.pdf',
        type: SourceType.pdf,
        studentId: 's1',
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(reader.openReadCalls, 1);
      expect(reader.bytesRead, bytes.length);
      expect(reader.servedChunkSizes, chunks.map((c) => c.length).toList(),
          reason: 'the reader exposes only openRead, so a whole-file buffer '
              'is impossible; every chunk is consumed individually');
      expect(
        sourceRepo.getStored(result.data!.id)!.contentHash,
        sha256.convert(bytes).toString(),
      );
    });

    test('a file exactly at the ceiling hashes by bytes and still dedupes',
        () async {
      final bytes = List<int>.generate(1024, (i) => i % 251);
      final sourceRepo = FakeSourceRepository();
      final reader = CountingFileReader(
        fileLength: bytes.length,
        chunks: [bytes.sublist(0, 512), bytes.sublist(512)],
      );
      final pipeline = hashingPipeline(
        sourceRepo: sourceRepo,
        reader: reader,
        maxInputBytes: bytes.length,
      );

      final first = await pipeline.processUpload(
        title: 'At ceiling',
        content: 'file:///virtual/a.bin',
        pickedFilePath: '/virtual/a.bin',
        type: SourceType.document,
        studentId: 's1',
      );
      expect(first.isSuccess, isTrue, reason: first.error);
      expect(reader.openReadCalls, 1,
          reason: 'exactly at the ceiling is accepted (<=)');
      expect(
        sourceRepo.getStored(first.data!.id)!.contentHash,
        sha256.convert(bytes).toString(),
      );

      // A pending source is not a duplicate yet: only a completed source
      // blocks re-upload (#343). Mark the first upload completed so the
      // dedupe path is exercised.
      final storedFirst = sourceRepo.getStored(first.data!.id)!;
      await sourceRepo.save(
        storedFirst.id,
        storedFirst.copyWith(
          processingStatus: ProcessingStatus.completed.name,
        ),
      );

      // The same bytes under another path are still a duplicate (#1313).
      final second = await pipeline.processUpload(
        title: 'Again',
        content: 'file:///virtual/b.bin',
        pickedFilePath: '/virtual/b.bin',
        type: SourceType.document,
        studentId: 's1',
      );
      expect(second.isFailure, isTrue);
      expect(second.error, contains('DUPLICATE'));
    });

    test('an unreadable file falls back to the URI hash (#1313)', () async {
      final sourceRepo = FakeSourceRepository();
      final reader = CountingFileReader(
        fileLength: 10,
        lengthError: const FileSystemException('missing file'),
      );
      final pipeline =
          hashingPipeline(sourceRepo: sourceRepo, reader: reader);
      const uri = 'file:///virtual/gone.pdf';

      final result = await pipeline.processUpload(
        title: 'Gone',
        content: uri,
        pickedFilePath: '/virtual/gone.pdf',
        type: SourceType.pdf,
        studentId: 's1',
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(reader.openReadCalls, 0);
      expect(
        sourceRepo.getStored(result.data!.id)!.contentHash,
        sha256.convert(utf8.encode(uri)).toString(),
      );

      // A read failure after a successful stat falls back the same way.
      final readFailRepo = FakeSourceRepository();
      final readFailReader = CountingFileReader(
        fileLength: 10,
        readError: const FileSystemException('broken read'),
      );
      final readFailPipeline =
          hashingPipeline(sourceRepo: readFailRepo, reader: readFailReader);
      final readFail = await readFailPipeline.processUpload(
        title: 'Broken',
        content: uri,
        pickedFilePath: '/virtual/gone.pdf',
        type: SourceType.pdf,
        studentId: 's1',
      );
      expect(readFail.isSuccess, isTrue, reason: readFail.error);
      expect(readFailReader.openReadCalls, 1);
      expect(
        readFailRepo.getStored(readFail.data!.id)!.contentHash,
        sha256.convert(utf8.encode(uri)).toString(),
      );
    });

    test('an oversized file is rejected by extraction without any hash read',
        () async {
      final dir = Directory.systemTemp.createTempSync('cp_ceiling');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/big.txt')
        ..writeAsStringSync('x' * 4096);
      final sourceRepo = FakeSourceRepository();
      final reader = CountingFileReader(fileLength: 4096);
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(),
        pdfExtractor: FakePdfExtractor(),
        transcriptionExtractor: FakeTranscriptionExtractor(),
        maxInputBytes: 1024,
      );
      addTearDown(extractor.dispose);
      final pipeline = buildPipeline(
        docExtractor: extractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        contentHashFileReader: reader,
      );

      final result = await pipeline.processFullPipeline(
        title: 'Big',
        content: 'file://${file.path}',
        pickedFilePath: file.path,
        type: SourceType.document,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('above the 1 KB limit'));
      expect(reader.bytesRead, 0,
          reason: 'the rejected file must never be read for hashing');
      expect(
        sourceRepo.getStored(sourceRepo.lastCreatedId!)!.processingStatus,
        ProcessingStatus.failed.name,
      );
    });

    test('Save Only copies a picked file into app-owned storage (#2471)',
        () async {
      final pickerDir = await Directory.systemTemp.createTemp('picker_cache_');
      final storeDir = await Directory.systemTemp.createTemp('source_store_');
      addTearDown(() async {
        for (final dir in [pickerDir, storeDir]) {
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      });
      final picked = File('${pickerDir.path}/notes.txt')
        ..writeAsStringSync('picked notes body');
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FileAwareDocumentExtractor(),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        sourceFilesDirectory: () async => storeDir,
      );

      final saved = await pipeline.processUpload(
        title: 'Notes',
        content: 'file://${picked.path}',
        type: SourceType.document,
        studentId: 's1',
        pickedFilePath: picked.path,
      );

      expect(saved.isSuccess, isTrue, reason: saved.error);
      final durableContent = saved.data!.content;
      expect(durableContent, startsWith('file://${storeDir.path}'));
      expect(durableContent, isNot(contains(pickerDir.path)));
      final durableFile = File(durableContent.substring(7));
      expect(await durableFile.exists(), isTrue);
      expect(await durableFile.readAsString(), 'picked notes body');

      // The picker cache is evicted...
      await picked.delete();
      expect(await durableFile.exists(), isTrue);

      // ...yet reprocessing the saved source still succeeds because its
      // content points at the app-owned copy, not the cache path.
      final reprocessed = await pipeline.reprocessSource(
        saved.data!,
        classificationModelId: 'c',
        summarizationModelId: 's',
        generationModelId: 'g',
      );
      expect(reprocessed.isSuccess, isTrue, reason: reprocessed.error);
    });

    test('re-picking the same file maps to the same durable path (#2471)',
        () async {
      final pickerDir = await Directory.systemTemp.createTemp('picker_cache_');
      final storeDir = await Directory.systemTemp.createTemp('source_store_');
      addTearDown(() async {
        for (final dir in [pickerDir, storeDir]) {
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      });
      final picked = File('${pickerDir.path}/notes.txt')
        ..writeAsStringSync('same bytes');
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FileAwareDocumentExtractor(),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        sourceFilesDirectory: () async => storeDir,
      );

      final first = await pipeline.processUpload(
        title: 'A',
        content: 'file://${picked.path}',
        type: SourceType.document,
        studentId: 's1',
        pickedFilePath: picked.path,
      );
      expect(first.isSuccess, isTrue, reason: first.error);
      // Only a completed source blocks re-upload (#343).
      final stored = sourceRepo.getStored(first.data!.id)!;
      await sourceRepo.save(
        stored.id,
        stored.copyWith(processingStatus: ProcessingStatus.completed.name),
      );
      final second = await pipeline.processUpload(
        title: 'B',
        content: 'file://${picked.path}',
        type: SourceType.document,
        studentId: 's1',
        pickedFilePath: picked.path,
      );

      // Deterministic durable name keeps duplicate detection working.
      expect(second.isFailure, isTrue);
      expect(second.error, contains('DUPLICATE'));
    });
  });

  group('ContentPipeline.processFullPipeline', () {
    test('routes extraction, classification and summarization', () async {
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'chunk one text'),
        SourceChunk(chunkIndex: 1, text: 'chunk two text'),
      ];
      final docExtractor = FakeDocumentExtractor(ExtractionResult(
        text: 'extracted text',
        extractionMethod: 'pdf_text_direct',
        chunks: chunks,
      ));
      final topic = Topic(
        id: 'topic-1',
        subjectId: '',
        title: 'Biology',
        description: '',
        syllabusText: '',
      );
      final topicRepo = FakeTopicRepository([topic]);
      final chunked = FakeChunkedContentProcessor(
        ClassificationResult(topicId: 'Biology', confidence: 1.0),
      );
      final sourceRepo = FakeSourceRepository();
      final webScraper = FakeWebScraper(
        Result.success(ScrapedPage(
          content: '',
          metadata: const PageMetadata(),
        )),
      );

      final pipeline = buildPipeline(
        docExtractor: docExtractor,
        chunked: chunked,
        sourceRepo: sourceRepo,
        topicRepo: topicRepo,
        webScraper: webScraper,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isSuccess, isTrue);
      final src = result.data!;
      expect(docExtractor.extractTextCalled, isTrue);
      expect(chunked.classifyCalled, isTrue);
      expect(chunked.summarizeCalled, isTrue);
      expect(src.topicId, 'topic-1');
      expect(src.topicConfidence, '1.00');
      expect(src.summary, 'fake summary');
      expect(src.processingStatus, 'completed');
    });

    test('runs the slide-deck stage by default when a generator is wired (#1095)', () async {
      final generator = FakeSlideDeckGenerator(Result.success([]));
      final topic = Topic(
        id: 'topic-1',
        subjectId: '',
        title: 'Biology',
        description: '',
        syllabusText: '',
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          // Two chunks: classification (which sets topicId) only runs
          // through classifyChunks when chunks.length > 1.
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'chunk one text'),
            SourceChunk(chunkIndex: 1, text: 'chunk two text'),
          ],
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([topic]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        slideDeckGenerator: generator,
      );

      // No generateSlideDecks argument: the stage must run by default
      // now that production wiring supplies a generator (#1095).
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-1');
      expect(generator.calls, 1);
      expect(generator.lastTopicId, 'topic-1');
    });

    test('caps persisted chunks at the ceiling for oversized pdf content',
        () async {
      final sourceRepo = FakeSourceRepository();
      final docExtractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(),
        pdfExtractor: FakePdfExtractor(),
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );
      addTearDown(docExtractor.dispose);
      final pipeline = buildPipeline(
        docExtractor: docExtractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final paragraph = 'w' * 2000;
      final content = List.filled(150, paragraph).join('\n\n');

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: content,
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.extractedText.length,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
      final persisted = SourceChunk.parse(stored.chunks).chunks;
      expect(persisted, isNotEmpty);
      expect(
          persisted.fold<int>(0, (sum, c) => sum + c.text.length),
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
      for (final chunk in persisted) {
        expect(chunk.text.length,
            lessThanOrEqualTo(ChunkedContentProcessor.maxCharsPerChunk));
      }
    });

    test('re-splits a giant extraction chunk instead of one giant prompt',
        () async {
      final sourceRepo = FakeSourceRepository();
      final giantText = 'g' * (ChunkedContentProcessor.maxCharsPerChunk * 2);
      final recording = RecordingChunkedProcessor(
        ClassificationResult(topicId: '', confidence: 0),
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(text: giantText, extractionMethod: 'x', chunks: [
            SourceChunk(chunkIndex: 0, text: giantText),
          ]),
        ),
        chunked: recording,
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'short content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      final seen = recording.seenChunks!;
      expect(seen.length, greaterThan(1));
      for (final chunk in seen) {
        expect(chunk.text.length,
            lessThanOrEqualTo(ChunkedContentProcessor.maxCharsPerChunk));
      }
    });

    test('persists figures from extraction result onto the Source', () async {
      final figures = [
        SourceFigure(
          pageNumber: 1,
          bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
          caption: 'Revenue chart',
          mimeType: 'image/jpeg',
          source: 'pdf',
        ),
      ];
      final docExtractor = FakeDocumentExtractor(ExtractionResult(
        text: 'extracted text with a chart on page 1',
        extractionMethod: 'pdf_text_direct',
        figures: figures,
      ));
      final sourceRepo = FakeSourceRepository();

      final pipeline = buildPipeline(
        docExtractor: docExtractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id);
      expect(stored, isNotNull);
      expect(stored!.figuresJson, isNotEmpty);
      // The persisted figuresJson must round-trip back to the same figures.
      final parsed = SourceFigure.parse(stored.figuresJson);
      expect(parsed.length, 1);
      expect(parsed[0].pageNumber, 1);
      expect(parsed[0].caption, 'Revenue chart');
      expect(parsed[0].mimeType, 'image/jpeg');
    });

    group('figure index reaches generation prompts (#3987)', () {
      SourceFigure figure({
        int page = 1,
        String caption = '',
        String mimeType = '',
        List<int> bytes = const [0xFF, 0xD8],
      }) =>
          SourceFigure(
            pageNumber: page,
            bytes: Uint8List.fromList(bytes),
            caption: caption,
            mimeType: mimeType,
            source: 'pdf',
          );

      Future<void> runPipeline({
        required List<SourceFigure> figures,
        required FakeLessonAgentService lessonService,
        required FakeSlideDeckGenerator slideGenerator,
        required FakeFlashcardGenerator flashcardGenerator,
        String text = 'extracted text about cells',
      }) async {
        final sourceRepo = FakeSourceRepository();
        final pipeline = buildPipeline(
          docExtractor: FakeDocumentExtractor(ExtractionResult(
            text: text,
            extractionMethod: 'pdf_text_direct',
            figures: figures,
            chunks: [
              SourceChunk(chunkIndex: 0, text: 'chunk one text'),
              SourceChunk(chunkIndex: 1, text: 'chunk two text'),
            ],
          )),
          chunked: FakeChunkedContentProcessor(
            ClassificationResult(topicId: 'Biology', confidence: 1.0),
          ),
          sourceRepo: sourceRepo,
          topicRepo: FakeTopicRepository([
            Topic(
              id: 'topic-1',
              subjectId: '',
              title: 'Biology',
              description: '',
              syllabusText: '',
            ),
          ]),
          webScraper: FakeWebScraper(
            Result.success(ScrapedPage(
              content: '',
              metadata: const PageMetadata(),
            )),
          ),
          lessonAgentService: lessonService,
          slideDeckGenerator: slideGenerator,
          flashcardGenerator: flashcardGenerator,
        );

        final result = await pipeline.processFullPipeline(
          title: 'T',
          content: 'some content',
          type: SourceType.pdf,
          studentId: 's1',
          classificationModelId: 'm',
          summarizationModelId: 'm',
          generationModelId: 'm',
          possibleTopics: ['Biology'],
          generateLessons: true,
          generateSlideDecks: true,
          generateFlashcards: true,
        );

        expect(result.isSuccess, isTrue);
        expect(sourceRepo.getStored(result.data!.id), isNotNull);
      }

      test(
          'a captioned figure is referenced in lesson, slide and flashcard '
          'prompts, never as bytes', () async {
        final lessonService = FakeLessonAgentService(null);
        final slideGenerator = FakeSlideDeckGenerator(Result.success([]));
        final flashcardGenerator = FakeFlashcardGenerator(Result.success([]));
        final figureBytes = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10];

        await runPipeline(
          figures: [
            figure(
              page: 3,
              caption: 'Revenue chart',
              mimeType: 'image/jpeg',
              bytes: figureBytes,
            ),
          ],
          lessonService: lessonService,
          slideGenerator: slideGenerator,
          flashcardGenerator: flashcardGenerator,
        );

        final prompts = <String?>[
          lessonService.lastSourceContent,
          slideGenerator.lastSourceContent,
          flashcardGenerator.input,
        ];
        for (final prompt in prompts) {
          expect(prompt, isNotNull);
          expect(prompt, contains('[Figure p.3] Revenue chart'));
          expect(prompt, isNot(contains(base64Encode(figureBytes))));
        }
      });

      test('a source without figures leaves every generator prompt unchanged',
          () async {
        final lessonService = FakeLessonAgentService(null);
        final slideGenerator = FakeSlideDeckGenerator(Result.success([]));
        final flashcardGenerator = FakeFlashcardGenerator(Result.success([]));

        await runPipeline(
          figures: const [],
          lessonService: lessonService,
          slideGenerator: slideGenerator,
          flashcardGenerator: flashcardGenerator,
        );

        expect(lessonService.lastSourceContent, 'extracted text about cells');
        expect(slideGenerator.lastSourceContent, 'extracted text about cells');
        expect(flashcardGenerator.input, 'extracted text about cells');
      });

      test('the index is capped at 20 figures with a truncation note',
          () async {
        final lessonService = FakeLessonAgentService(null);
        final slideGenerator = FakeSlideDeckGenerator(Result.success([]));
        final flashcardGenerator = FakeFlashcardGenerator(Result.success([]));

        await runPipeline(
          figures: [
            for (var i = 0; i < 25; i++)
              figure(page: i + 1, caption: 'chart $i'),
          ],
          lessonService: lessonService,
          slideGenerator: slideGenerator,
          flashcardGenerator: flashcardGenerator,
        );

        final prompt = lessonService.lastSourceContent!;
        expect(RegExp(r'\[Figure ').allMatches(prompt).length, 20);
        expect(prompt, contains('chart 19'));
        expect(prompt, isNot(contains('chart 20')));
        expect(prompt, contains('[5 more figure(s) omitted]'));
      });

      test('untitled figures fall back to page and MIME placeholders',
          () async {
        final lessonService = FakeLessonAgentService(null);
        final slideGenerator = FakeSlideDeckGenerator(Result.success([]));
        final flashcardGenerator = FakeFlashcardGenerator(Result.success([]));

        await runPipeline(
          figures: [
            figure(page: 0),
            figure(page: 2, mimeType: 'image/png'),
          ],
          lessonService: lessonService,
          slideGenerator: slideGenerator,
          flashcardGenerator: flashcardGenerator,
        );

        final prompt = flashcardGenerator.input!;
        expect(prompt, contains('[Figure page unknown] untitled image'));
        expect(prompt, contains('[Figure p.2] untitled image/png image'));
      });

      test('the figure index survives the lesson prompt bound', () async {
        final lessonService = FakeLessonAgentService(null);
        final slideGenerator = FakeSlideDeckGenerator(Result.success([]));
        final flashcardGenerator = FakeFlashcardGenerator(Result.success([]));
        final longText = 'w' * 9000;

        await runPipeline(
          text: longText,
          figures: [figure(page: 1, caption: 'Long-source chart')],
          lessonService: lessonService,
          slideGenerator: slideGenerator,
          flashcardGenerator: flashcardGenerator,
        );

        final prompt = lessonService.lastSourceContent!;
        expect(prompt.length, greaterThan(8000));
        expect(prompt, startsWith('w' * 8000));
        expect(prompt, contains('[Figure p.1] Long-source chart'));
      });
    });

    test('image-only DOCX fails the pipeline and never stores the file URI',
        () async {
      // #3712: a figures-only office document used to "succeed" with empty
      // text, so the pipeline fell back to the `file://` URI as content for
      // classification and chunking. It must now fail before those stages.
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final documentXml =
          '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
          '<w:body>'
          '<w:p><w:r><w:drawing><wp:inline>'
          '<a:blip r:embed="rId1"/>'
          '</wp:inline></w:drawing></w:r></w:p>'
          '</w:body>'
          '</w:document>';
      final relsXml = '<Relationships xmlns="r">'
          '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
          '</Relationships>';
      final archive = Archive()
        ..addFile(ArchiveFile(
            'word/document.xml', documentXml.length, utf8.encode(documentXml)))
        ..addFile(ArchiveFile('word/_rels/document.xml.rels',
            relsXml.length, utf8.encode(relsXml)))
        ..addFile(ArchiveFile(
            'word/media/image1.png', pngBytes.length, pngBytes));

      final dir = await Directory.systemTemp.createTemp('sk_pipeline_img_only');
      try {
        final path = '${dir.path}/image_only.docx';
        await File(path).writeAsBytes(ZipEncoder().encode(archive)!);
        final sourceRepo = FakeSourceRepository();
        final pipeline = buildPipeline(
          docExtractor: DocumentExtractor(
            modelId: 'm',
            localeName: 'en',
            ocrExtractor: FakeOcrExtractor(),
            pdfExtractor: FakePdfExtractor(),
            transcriptionExtractor: FakeTranscriptionExtractor(),
          ),
          chunked: FakeChunkedContentProcessor(
            ClassificationResult(topicId: '', confidence: 0),
          ),
          sourceRepo: sourceRepo,
          topicRepo: FakeTopicRepository([]),
          webScraper: FakeWebScraper(
            Result.success(ScrapedPage(
              content: '',
              metadata: const PageMetadata(),
            )),
          ),
        );

        final result = await pipeline.processFullPipeline(
          title: 'Image only',
          content: 'file://$path',
          type: SourceType.document,
          pickedFilePath: path,
          studentId: 's1',
          classificationModelId: 'm',
          summarizationModelId: 'm',
          generationModelId: 'm',
        );

        expect(result.isFailure, isTrue);
        final storedSources = (await sourceRepo.getAll()).data ?? [];
        expect(storedSources, isNotEmpty);
        for (final source in storedSources) {
          expect(source.extractedText, isNot(contains('file://')));
          expect(source.chunks, isNot(contains('file://')));
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    for (final mode in ['mixed', 'all', 'partial index', 'no topics']) {
      test('Jev keeps uncertain material and source provenance ($mode)', () async {
        final llm = ModelCapturingLlmService();
        final flashcards = FakeFlashcardGenerator(Result.success([]));
        final requests = <http.Request>[];
        const credits = 'Publication credits';
        const study = 'Photosynthesis requires light.';
        final extra = mode == 'partial index' ? '\nExtra notes' : '';
        final raw = '$credits\n\n$study$extra';
        final pipeline = ContentPipeline(
          llmService: llm,
          jev: JevDocumentService(
            key: const ApiCredential('test'),
            client: MockClient((req) async {
              requests.add(req);
              final text = jsonDecode(req.body)['state'];
              final skip = text == credits || mode == 'all';
              return http.Response(jsonEncode({
                'answers': {
                  'topic': {
                    'type': 'choice', 'choice': 't0', 'confidence': .94,
                    'probabilities': {'t0': .94, 'unsure': .06},
                  },
                  'material': {
                    'type': 'choice', 'choice': skip ? 'boilerplate' : 'unsure',
                    'confidence': 1,
                    'probabilities': {
                      'study': 0, 'boilerplate': skip ? 1 : 0, 'unsure': skip ? 0 : 1,
                    },
                  },
                },
              }), 200);
            }),
          ),
          sourceRepository: FakeSourceRepository(),
          topicRepository: FakeTopicRepository([
            Topic(id: 'bio', subjectId: '', title: 'Biology',
                description: '', syllabusText: ''),
          ]),
          questionRepository: FakeQuestionRepository(),
          flashcardGenerator: flashcards,
          documentExtractor: FakeDocumentExtractor(ExtractionResult(
            text: raw,
            chunks: [
              SourceChunk(chunkIndex: 0, text: credits),
              SourceChunk(chunkIndex: 1, text: study),
            ],
          )),
          transcriptionModelId: 'transcribe',
          localeName: 'en',
        );
        final result = await pipeline.processFullPipeline(
          title: 'Notes', content: raw, type: SourceType.pdf, studentId: 's1',
          classificationModelId: 'classify', summarizationModelId: 'summarize',
          generationModelId: 'generate', topicId: 'bio',
          possibleTopics: mode == 'no topics' ? [] : ['Biology'],
          generateQuestions: true, generateFlashcards: true,
        );
        expect(result.isSuccess, isTrue, reason: result.error);
        expect(result.data!.extractedText, raw);
        expect(SourceChunk.parse(result.data!.chunks).chunks, hasLength(2));
        expect(requests, hasLength(2));
        final questions = jsonDecode(requests.first.body)['questions'] as Map;
        expect(questions.containsKey('topic'), mode != 'no topics');
        expect(questions['material']['criteria'], contains('unsure'));
        if (mode == 'all') {
          expect(llm.prompts.join(), contains(credits));
        } else {
          expect(llm.capturedModelIds, ['summarize', 'generate']);
          expect(llm.prompts, everyElement(contains(study)));
          expect(llm.prompts.join(), isNot(contains(credits)));
        }
        expect(flashcards.input, mode == 'all' || mode == 'partial index' ? raw : study);
      });
    }

    for (final accept in [true, false]) {
      test('single source uses Jev with classification fallback (accept=$accept)', () async {
        final llm = ModelCapturingLlmService();
        final pipeline = ContentPipeline(
          llmService: llm,
          jev: JevDocumentService(
            key: const ApiCredential('test'),
            client: MockClient((_) async => accept
                ? http.Response(jsonEncode({
                    'answers': {
                      'topic': {
                        'type': 'choice', 'choice': 't0', 'confidence': .94,
                        'probabilities': {'t0': .94, 'unsure': .06},
                      },
                    },
                  }), 200)
                : http.Response('unavailable', 503)),
          ),
          sourceRepository: FakeSourceRepository(),
          topicRepository: FakeTopicRepository([
            Topic(id: 'bio', subjectId: '', title: 'Biology',
                description: '', syllabusText: ''),
          ]),
          questionRepository: FakeQuestionRepository(),
          documentExtractor: FakeDocumentExtractor(ExtractionResult(
            text: 'Cells', extractionMethod: 'pdf_text_direct',
          )),
          transcriptionModelId: 'transcribe',
          localeName: 'en',
        );
        final result = await pipeline.processFullPipeline(
          title: 'Notes', content: 'Cells', type: SourceType.pdf, studentId: 's1',
          classificationModelId: 'classify', summarizationModelId: 'summarize',
          generationModelId: 'generate', possibleTopics: ['Biology'],
          generateQuestions: false,
        );
        expect(result.isSuccess, isTrue);
        expect(llm.capturedModelIds, [if (!accept) 'classify', 'summarize']);
        if (accept) {
          expect(result.data!.topicId, 'bio');
          // One documented meaning for every source size: the share of
          // attempted chunks agreeing on the persisted topic (1 of 1 here),
          // not Jev's self-reported 0.94 probability (#3304).
          expect(result.data!.topicConfidence, '1.00');
          expect(result.data!.topicClassifier, 'jev');
        } else {
          expect(result.data!.topicId, isEmpty);
          expect(result.data!.topicConfidence, isEmpty);
          expect(result.data!.topicClassifier, isEmpty);
        }
      });
    }

    test('routes per-task models to classification, summarization and generation', () async {
      final fakeLlm = ModelCapturingLlmService();
      final docExtractor = FakeDocumentExtractor(ExtractionResult(
        text: 'extracted text',
        extractionMethod: 'pdf_text_direct',
      ));
      final topicRepo = FakeTopicRepository([
        Topic(
          id: 'topic-1',
          subjectId: '',
          title: 'Biology',
          description: '',
          syllabusText: '',
        ),
      ]);
      final pipeline = ContentPipeline(
        llmService: fakeLlm,
        sourceRepository: FakeSourceRepository(),
        topicRepository: topicRepo,
        questionRepository: FakeQuestionRepository(),
        documentExtractor: docExtractor,
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        transcriptionModelId: 'transcription-model',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'classification-model',
        summarizationModelId: 'summarization-model',
        generationModelId: 'generation-model',
        possibleTopics: ['Biology'],
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);

      // All pipeline LLM calls must be attributed to the 'pdf_ingestion' prep
      // feature so fromFeature maps them to LlmTaskType.background (prep bucket)
      // instead of classification/summarization/generation (live bucket).
      expect(fakeLlm.capturedFeatures, everyElement('pdf_ingestion'));

      // Each pipeline stage must call the LLM with its own per-task model
      // instead of one global model. Since all calls share the same feature,
      // verify via the ordered model ID sequence.
      expect(
        fakeLlm.capturedModelIds,
        equals([
          'classification-model',
          'summarization-model',
          'generation-model',
        ]),
      );
    });

    test('returns failure when the initial source creation fails', () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(text: 't', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FailingCreateSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated create failure');
    });

    test('returns failure when a stage save fails', () async {
      final sourceRepo = FailingSaveSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(text: 'extracted', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated save failure');
      // The created source must not be reported as completed when a save fails.
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus, ProcessingStatus.pending.name);
    });

    test('returns failure when the final completed save fails', () async {
      final sourceRepo = FailCompletedSaveSourceRepository();
      final docExtractor = FakeDocumentExtractor(ExtractionResult(
        text: 'extracted text',
        extractionMethod: 'pdf_text_direct',
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'chunk one text'),
          SourceChunk(chunkIndex: 1, text: 'chunk two text'),
        ],
      ));
      final topicRepo = FakeTopicRepository([
        Topic(
          id: 'topic-1',
          subjectId: '',
          title: 'Biology',
          description: '',
          syllabusText: '',
        ),
      ]);
      final chunked = FakeChunkedContentProcessor(
        ClassificationResult(topicId: 'Biology', confidence: 1.0),
      );
      final pipeline = buildPipeline(
        docExtractor: docExtractor,
        chunked: chunked,
        sourceRepo: sourceRepo,
        topicRepo: topicRepo,
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated final save failure');
      // Every intermediate stage save succeeded, but the source must not carry a
      // 'completed' status because the final save failed.
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus, isNot(ProcessingStatus.completed.name));
    });

    test('returns failure when post-regeneration stale question deletion fails',
        () async {
      final questionRepo = FailingDeleteQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
        oldQuestionIds: ['q-old-1', 'q-old-2'],
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated question delete failure');
      // Deletion aborts on the first failed stale question.
      expect(questionRepo.deletedKeys, ['q-old-1']);
      // Two-phase replacement (#338): the new bank is persisted before any
      // stale delete runs, so the source only references questions that
      // still exist even when the cleanup fails.
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.generatedQuestionIds, hasLength(2));
      expect(stored.generatedQuestionIds, isNot(contains('q-old-1')));
      expect(stored.generatedQuestionIds, isNot(contains('q-old-2')));
      // The source must not be reported as completed when the
      // stale-question cleanup fails.
      expect(stored.processingStatus, isNot(ProcessingStatus.completed.name));
    });

    test('keep-old links new and existing questions once (#3572)',
        () async {
      final questionRepo = RecordingQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.reprocessSource(
        Source(
          id: 'existing',
          title: 'T',
          type: SourceType.pdf,
          studentId: 's1',
          subjectId: 'sub1',
          extractedText: 'some content',
          generatedQuestionIds: ['q-old-1', 'q-old-1'],
          createdAt: DateTime(2024),
        ),
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
        keepOldQuestions: true,
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(questionRepo.deletedKeys, isEmpty);
      final ids = sourceRepo.getStored('existing')!.generatedQuestionIds;
      expect(ids, hasLength(3));
      expect(ids.toSet(), hasLength(3));
      expect(ids.last, 'q-old-1');
      expect(result.data!.generatedQuestionIds, ids);
    });

    test('deletes stale questions only after successful regeneration',
        () async {
      final questionRepo = RecordingQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
        oldQuestionIds: ['q-old-1'],
      );

      expect(result.isSuccess, isTrue);
      expect(questionRepo.deletedKeys, ['q-old-1']);
      // The new bank replaces the stale ids; generatedQuestionIds must
      // never reference a deleted question (#338).
      expect(result.data!.generatedQuestionIds, hasLength(2));
      expect(result.data!.generatedQuestionIds, isNot(contains('q-old-1')));
      expect(result.data!.processingStatus, ProcessingStatus.completed.name);
    });

    test('surfaces partial chunk failures instead of silently completing',
        () async {
      final sourceRepo = FakeSourceRepository();
      final chunked = PartialFailureChunkedProcessor(
        ClassificationResult(topicId: '', confidence: 0),
        3,
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'chunk one text'),
            SourceChunk(chunkIndex: 1, text: 'chunk two text'),
          ],
        )),
        chunked: chunked,
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      final src = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      // No question was produced, so the run fails (#1989) and the
      // chunk failures stay visible.
      expect(src.processingStatus, ProcessingStatus.failed.name);
      expect(src.errorMessage, contains('3 chunk(s) failed'));
      final stored = sourceRepo.getStored(src.id)!;
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedChunkCount'], 3);
      expect(stored.errorMessage, contains('3 chunk(s) failed'));
    });

    test('persists extraction warnings while keeping the extracted text (#2147)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'partial transcript',
          extractionMethod: 'chunked_asr_partial',
          warnings: const [
            '1 of 3 chunk(s) failed ASR transcription: Whisper API error: 429',
          ],
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.audio,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      final src = result.data!;
      // The partial transcript is kept...
      expect(src.extractedText, 'partial transcript');
      // ...and the failed chunk is recorded instead of a clean success.
      expect(src.errorMessage, contains('1 of 3'));
      final stored = sourceRepo.getStored(src.id)!;
      expect(stored.errorMessage, contains('1 of 3'));
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['warnings'],
          ['1 of 3 chunk(s) failed ASR transcription: Whisper API error: 429']);
    });

    test('returns DUPLICATE failure when a matching source already exists',
        () async {
      final content = 'shared content';
      final existing = Source(
        id: 'existing',
        title: 'Old',
        type: SourceType.pdf,
        content: content,
        studentId: 's1',
        contentHash: sha256.convert(utf8.encode(content)).toString(),
        processingStatus: ProcessingStatus.completed.name,
      );
      final sourceRepo = FakeSourceRepository();
      await sourceRepo.create(existing);

      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: 't', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: content,
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('DUPLICATE'));
    });

    test('retries a failed source with the same content instead of DUPLICATE',
        () async {
      // A bulk job whose first attempt failed carries no existingSourceId
      // on retry: the pipeline must reuse the failed record and succeed
      // instead of rejecting the same content as DUPLICATE (#343).
      final content = 'retryable content';
      final existing = Source(
        id: 'failed-src',
        title: 'Old',
        type: SourceType.pdf,
        content: content,
        studentId: 's1',
        contentHash: sha256.convert(utf8.encode(content)).toString(),
        processingStatus: ProcessingStatus.failed.name,
      );
      final sourceRepo = FakeSourceRepository();
      await sourceRepo.create(existing);

      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: content,
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      // The retry updates the same record instead of stacking a duplicate.
      expect(result.data!.id, 'failed-src');
      expect(result.data!.processingStatus, ProcessingStatus.completed.name);
      final stored = sourceRepo.getStored('failed-src')!;
      expect(stored.processingStatus, ProcessingStatus.completed.name);
    });

    test('full pipeline canonical duplicate check is student-scoped (#2483)',
        () async {
      final existing = Source(
        id: 'a-src',
        title: 'A page',
        type: SourceType.externalResource,
        content: 'student a page',
        studentId: 's1',
        sourceUrl: 'https://example.com/shared',
        processingStatus: ProcessingStatus.completed.name,
      );
      final sourceRepo = FakeSourceRepository();
      await sourceRepo.create(existing);

      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      // Same canonical page, different content hash, different student: the
      // full pipeline must ingest it instead of rejecting A's duplicate.
      final result = await pipeline.processFullPipeline(
        title: 'B page',
        content: 'student b page',
        type: SourceType.externalResource,
        studentId: 's2',
        pageMetadata: const PageMetadata(
          canonicalUrl: 'https://example.com/shared',
        ),
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.studentId, 's2');
    });

    test('a source read failure is surfaced in the full pipeline too '
        '(#1313, #579)', () async {
      // Same fail-closed contract as processUpload: an unreadable dedupe
      // index must abort before any source is created or overwritten.
      final sourceRepo = FailingGetAllSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: 't', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated read failure'));
      expect(sourceRepo.lastCreatedId, isNull);
    });

    test('clamps dense-page questions to per-chunk cap in single-chunk path',
        () async {
      // The dense-page scenario: one chunk = whole source (single-chunk path),
      // and the LLM dumps far more questions than the per-chunk cap (K=8).
      final questionRepo = CountingQuestionRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(200)),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'dense page content',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'dense page content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      // Per-chunk cap (K=8) must bound the bank even when the LLM dumps 200.
      expect(
        result.data!.generatedQuestionIds.length,
        ChunkedContentProcessor.maxQuestionsPerChunk,
      );
      expect(
        questionRepo.createdQuestions,
        hasLength(ChunkedContentProcessor.maxQuestionsPerChunk),
      );
    });

    test('persists valid question after 8 invalid ones in a chunk (#1776)',
        () async {
      // 8 invalid (missing explanation) followed by 1 valid: the per-chunk
      // cap must not drop the valid 9th item, and it must be persisted.
      final invalid = List.generate(
        8,
        (i) => jsonEncode({
          'text': 'Invalid $i',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
        }),
      );
      final valid = jsonEncode({
        'text': 'Valid survivor',
        'type': 'singleChoice',
        'correctAnswer': 'a',
        'options': ['a', 'b'],
        'explanation': 'because',
      });
      final questionRepo = CountingQuestionRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService('[${[...invalid, valid].join(',')}]'),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'dense page content',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'dense page content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      expect(questionRepo.createdQuestions, hasLength(1));
      expect(questionRepo.createdQuestions.single.text, 'Valid survivor');
    });

    test('marks AI-generated questions as pending validation', () async {
      // Vision Next-Term §4.3 / agent_must_read.md §9: every auto-created
      // artefact must carry a validation status until a human/validator
      // approves it. Questions born from the ingestion pipeline are
      // AI-generated and must default to ValidationStatus.pending so they
      // are never blindly trusted.
      final questionRepo = CountingQuestionRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(10)),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'dense page content',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'dense page content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      expect(questionRepo.createdQuestions, isNotEmpty);
      // Gate assertion: every AI-generated question must be pending.
      expect(
        questionRepo.createdQuestions.every(
          (q) => q.validationStatus == ValidationStatus.pending,
        ),
        isTrue,
        reason: 'AI-generated questions must be marked ValidationStatus.pending '
            'until manually approved',
      );
    });
  });

  // --- stage-failure surfacing (#825, #826, #827) ---
  group('ContentPipeline stage-failure surfacing (#825,#826,#827)', () {
    Topic biologyTopic() => Topic(
          id: 'topic-1',
          subjectId: '',
          title: 'Biology',
          description: '',
          syllabusText: '',
        );

    List<SourceChunk> twoChunks() => [
          SourceChunk(chunkIndex: 0, text: 'chunk one text'),
          SourceChunk(chunkIndex: 1, text: 'chunk two text'),
        ];

    FakeWebScraper webScraper() => FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        );

    test('null lesson result is surfaced on the source, not logged complete (#825)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final lessonService = FakeLessonAgentService(null);
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: webScraper(),
        lessonAgentService: lessonService,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateLessons: true,
      );

      expect(lessonService.generateFromSourceCalls, 1);
      expect(result.isSuccess, isTrue);
      expect(result.data!.errorMessage, contains('Lesson generation failed'));
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.errorMessage, contains('Lesson generation failed'));
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['lessonGenerationFailed'], isTrue);
    });

    test('successful lesson generation leaves no lesson-failure marker (#825)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final lesson = Lesson(
        id: 'lesson-1',
        subjectId: '',
        title: 'T',
        topicId: 'topic-1',
        generatedBy: GeneratedBy.ai,
        createdAt: DateTime(2024, 1, 1),
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: webScraper(),
        lessonAgentService: FakeLessonAgentService(lesson),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateLessons: true,
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.errorMessage, isNot(contains('Lesson generation failed')));
      expect(stored.generatedLessonIds, ['lesson-1'],
          reason: 'the created lesson must be linked back to its source (#3479)');
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta.containsKey('lessonGenerationFailed'), isFalse);
    });

    test('reprocessing keeps earlier lesson links while their rows exist (#4110)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final lesson = Lesson(
        id: 'lesson-new',
        subjectId: '',
        title: 'T',
        topicId: 'topic-1',
        generatedBy: GeneratedBy.ai,
        createdAt: DateTime(2024, 1, 1),
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: webScraper(),
        lessonAgentService: FakeLessonAgentService(lesson),
      );
      final existing = Source(
        id: 'src-1',
        title: 'T',
        type: SourceType.pdf,
        content: 'original content',
        studentId: 's1',
        extractedText: 'extracted text here',
        generatedLessonIds: ['lesson-old'],
      );
      await sourceRepo.create(existing);

      final result = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateLessons: true,
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored('src-1')!;
      expect(stored.generatedLessonIds, ['lesson-old', 'lesson-new']);
    });

    test('all question saves failing surfaces a failure, not silent completion (#826)',
        () async {
      final questionRepo = FailingCreateQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: webScraper(),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(questionRepo.attempts, 2);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('failed to persist'));
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, contains('failed to persist'));
      expect(stored.generatedQuestionIds, isEmpty);
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedQuestionSaveCount'], 2);
    });

    test('chunked-path question save failures surface a failure (#826)', () async {
      final questionRepo = FailingCreateQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        webScraper: webScraper(),
        chunkedProcessor: ChunkedQuestionsProcessor(),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(questionRepo.attempts, 2);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('failed to persist'));
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedQuestionSaveCount'], 2);
    });

    test('malformed item mid-loop neither aborts nor duplicates the question set (#1389)',
        () async {
      final questionRepo = CountingQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final llm = ModelCapturingLlmService();
      final pipeline = ContentPipeline(
        llmService: llm,
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        webScraper: webScraper(),
        chunkedProcessor: MalformedThenValidQuestionsProcessor(),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      // Exactly the one fully valid item: master's decoder (#2156) skips
      // both the malformed and the mistyped items instead of salvaging
      // them, and no single-call fallback runs.
      expect(questionRepo.createdQuestions, hasLength(1));
      final persistedIds =
          questionRepo.createdQuestions.map((q) => q.id).toList();
      expect(result.data!.generatedQuestionIds, unorderedEquals(persistedIds));
      expect(
        llm.capturedModelIds,
        isEmpty,
        reason: 'a malformed item must not trigger the single-call fallback',
      );
    });

    test('a mid-loop throw keeps already-persisted question ids (#1389)',
        () async {
      final questionRepo = ThrowingCreateQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final llm = ModelCapturingLlmService();
      final pipeline = ContentPipeline(
        llmService: llm,
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        webScraper: webScraper(),
        chunkedProcessor: ChunkedQuestionsProcessor(),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      // The first question persisted before the second create threw: its id
      // is kept and linked to the source instead of being regenerated.
      expect(questionRepo.attempts, 2);
      expect(questionRepo.createdIds, hasLength(1));
      expect(result.isSuccess, isTrue);
      expect(result.data!.generatedQuestionIds, questionRepo.createdIds);
      expect(
        llm.capturedModelIds,
        isEmpty,
        reason: 'the fallback would regenerate the same material',
      );
    });

    test('partial question save failure is surfaced but persisted questions kept (#826)',
        () async {
      final questionRepo = FlakyCreateQuestionRepository(1);
      final sourceRepo = FakeSourceRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: webScraper(),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.generatedQuestionIds, hasLength(1));
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.processingStatus, ProcessingStatus.completed.name);
      expect(
        stored.errorMessage,
        contains('1 generated question(s) failed to persist'),
      );
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedQuestionSaveCount'], 1);
    });

    test(
        'post-generation source save failure rolls back the unlinked question bank (#2231)',
        () async {
      final sourceRepo = FailQuestionIdsSaveSourceRepository();
      final questionRepo = BankTrackingQuestionRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: webScraper(),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated question-ids save failure');
      // The source never recorded the ids, so the just-created questions
      // must not survive in the bank as unlinked duplicates for the next run.
      expect(questionRepo.bank, isEmpty);
      expect(questionRepo.deletedKeys, hasLength(2));
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(stored.generatedQuestionIds, isEmpty);
    });

    test('re-split chunks are persisted exactly as processed (#827)', () async {
      final sourceRepo = FakeSourceRepository();
      final giantText = 'g' * (ChunkedContentProcessor.maxCharsPerChunk * 2);
      final recording = RecordingChunkedProcessor(
        ClassificationResult(topicId: '', confidence: 0),
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(text: giantText, extractionMethod: 'x', chunks: [
            SourceChunk(chunkIndex: 0, text: giantText),
          ]),
        ),
        chunked: recording,
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'short content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      final seen = recording.seenChunks!;
      expect(seen.length, greaterThan(1));
      final stored = sourceRepo.getStored(result.data!.id)!;
      final persisted = SourceChunk.parse(stored.chunks).chunks;
      expect(persisted.length, seen.length);
      expect(
        persisted.map((c) => c.text).toList(),
        seen.map((c) => c.text).toList(),
      );
      expect(
        persisted.map((c) => c.chunkIndex).toList(),
        seen.map((c) => c.chunkIndex).toList(),
      );
    });

    test('extraction without chunks persists chunks derived from the text (#827)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'photosynthesis converts sunlight into energy in plants',
          extractionMethod: 'direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.textbook,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      final persisted = SourceChunk.parse(stored.chunks).chunks;
      expect(persisted.length, 1);
      expect(persisted.single.text, contains('photosynthesis'));
    });
  });

  // --- total/partial LLM failure gate (issue #681) ---
  // With every LLM stage failing and generateQuestions: false the source
  // must persist as failed instead of completed; when some stage still
  // produced content the pipeline completes with failedChunkCount surfaced.
  group('ContentPipeline all-LLM-failure gate (#681)', () {
    List<SourceChunk> twoChunks() => [
      SourceChunk(chunkIndex: 0, text: 'chunk one text'),
      SourceChunk(chunkIndex: 1, text: 'chunk two text'),
    ];

    test('fails and persists failed when every LLM stage fails', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FailingLlmChunkedProcessor(),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        // generateQuestions defaults to false: the gate must not depend
        // on the question branch having run.
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('chunk(s) failed'));
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus, ProcessingStatus.failed.name);
      expect(stored.topicId, isEmpty);
      expect(stored.summary, isEmpty);
      expect(stored.generatedQuestionIds, isEmpty);
      expect(stored.errorMessage, contains('chunk(s) failed'));
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedChunkCount'], greaterThan(0));
    });

    test('completes with failedChunkCount when a stage still produced '
        'content', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FailingLlmChunkedProcessor(summarySucceeds: true),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.processingStatus, ProcessingStatus.completed.name);
      expect(stored.summary, 'fake summary');
      expect(stored.errorMessage, contains('chunk(s) failed'));
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedChunkCount'], greaterThan(0));
    });
  });

  // --- single-chunk LLM failure gate (issue #2530) ---
  // With one chunk the pipeline uses the single-call helpers; a total LLM
  // outage there must end failed, and a partial outage must still complete
  // with the failure recorded.
  group('ContentPipeline single-chunk failure gate (#2530)', () {
    List<SourceChunk> oneChunk() => [
          SourceChunk(chunkIndex: 0, text: 'single chunk text'),
        ];

    test('fails the source when every single-chunk LLM call fails', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: oneChunk(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
        llmService: ScriptedLlmService([
          Result.failure('simulated LLM outage'),
        ]),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, isNotEmpty);
      expect(stored.topicId, isEmpty);
      expect(stored.summary, isEmpty);
      expect(stored.generatedQuestionIds, isEmpty);
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedChunkCount'], greaterThan(0));
    });

    test('keeps the summary but fails when question '
        'generation fails (#1989)', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: oneChunk(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
        // Master routes classification through the chunked processor, so
        // the scripted calls are summary (succeeds) then question
        // generation (fails) (#2530 partial outage).
        llmService: ScriptedLlmService([
          Result.success('partial summary'),
          Result.failure('simulated generation failure'),
        ]),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.summary, 'partial summary');
      expect(stored.errorMessage, contains('no questions were generated'));
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['failedChunkCount'], greaterThan(0));
    });
  });

  // --- topic resolution determinism (issue #682) ---
  // An exact normalized match must win over a superstring listed first;
  // without an exact match the longest containment candidate wins,
  // independent of list/Hive insertion order.
  group('ContentPipeline topic resolution (#682)', () {
    Topic topic(String id, String title, {String subjectId = ''}) => Topic(
      id: id,
      subjectId: subjectId,
      title: title,
      description: '',
      syllabusText: '',
    );

    List<SourceChunk> twoChunks() => [
      SourceChunk(chunkIndex: 0, text: 'chunk one text'),
      SourceChunk(chunkIndex: 1, text: 'chunk two text'),
    ];

    test('chunked classification resolves the exact topic, not the '
        'superstring listed first', () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          topic('topic-cell', 'Cell Biology'),
          topic('topic-bio', 'Biology'),
        ]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Cell Biology', 'Biology'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-bio');
    });

    test('mixed-topic document tags each question with its chunk topic '
        '(#2232)', () async {
      final questionRepo = CountingQuestionRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: MixedTopicChunkedProcessor(),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          topic('topic-bio', 'Biology'),
          topic('topic-chem', 'Chemistry'),
        ]),
        questionRepository: questionRepo,
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology', 'Chemistry'],
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      // Source keeps the majority winner...
      expect(result.data!.topicId, 'topic-bio');
      // ...but every question carries its own chunk's topic instead of all
      // collapsing to the winner.
      expect(questionRepo.createdQuestions, hasLength(2));
      expect(questionRepo.createdQuestions[0].topicId, 'topic-bio');
      expect(questionRepo.createdQuestions[1].topicId, 'topic-chem');
    });

    test('single-chunk classification resolves the exact topic, not the '
        'superstring listed first', () async {
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(
          topicChoiceAnswer(['Cell Biology', 'Biology'], 'Biology'),
        ),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([
          topic('topic-cell', 'Cell Biology'),
          topic('topic-bio', 'Biology'),
        ]),
        questionRepository: FakeQuestionRepository(),
        documentExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
          ),
        ),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Cell Biology', 'Biology'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-bio');
    });

    test('does not guess a classifier answer outside its candidate enum',
        () async {
      // possibleTopics is the classifier's enum: 'Biology' is not one of
      // them, so it must not be resolved by substring containment into
      // 'Marine Biology' (architect marker: classifier-answer-text-scraping,
      // #3304). Legacy stored titles are still matched on token boundaries
      // inside the repository search - covered by the next test.
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          topic('topic-cell', 'Cell Biology'),
          topic('topic-marine', 'Marine Biology'),
        ]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Cell Biology', 'Marine Biology'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isEmpty);
    });

    test('repository lookup prefers the longest containing title when no '
        'exact stored topic exists', () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          topic('topic-cell', 'Cell Biology'),
          topic('topic-marine', 'Marine Biology'),
        ]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-marine');
    });

    test('does not link a same-titled topic from another subject (#2336)',
        () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Algebra', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          // Same title under Math listed first: must not win for a
          // Physics upload.
          topic('topic-math-algebra', 'Algebra', subjectId: 'math'),
          topic('topic-physics-algebra', 'Algebra', subjectId: 'physics'),
        ]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 'physics',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Algebra'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-physics-algebra');
    });

    test(
        'prefers the source subject\'s containment match over another '
        'subject\'s exact match (#1520)', () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Algebra', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          // Exact title match, but under Math: the pre-fix global scan
          // returned it immediately for a Physics upload.
          topic('topic-math-algebra', 'Algebra', subjectId: 'math'),
          topic('topic-physics-algebra-1', 'Algebra I', subjectId: 'physics'),
        ]),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 'physics',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Algebra'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-physics-algebra-1');
    });

    test('only other-subject topic exists: it is not linked (#2336)',
        () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(
          ExtractionResult(
            text: 'extracted text',
            extractionMethod: 'pdf_text_direct',
            chunks: twoChunks(),
          ),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Algebra', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          topic('topic-math-algebra', 'Algebra', subjectId: 'math'),
        ]),
        // With no Physics match, resolution tries to auto-create under
        // Physics; the failing link makes that return '' rather than
        // falling back to the Math topic.
        subjectRepository: FailingLinkSubjectRepository(),
        webScraper: FakeWebScraper(
          Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          ),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 'physics',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Algebra'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isEmpty);
    });
  });

  // --- reprocess integrity (issue #338) ---
  // Reprocessing must generate and persist the replacement bank before
  // deleting anything. When regeneration yields no questions, the old
  // bank stays linked, an error is recorded, and the source is not
  // marked completed.
  group('ContentPipeline reprocess integrity (#338)', () {
    test('reprocess with failing generation keeps the old bank and fails',
        () async {
      final questionRepo = RecordingQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        questionRepository: questionRepo,
        llmService: FakeLlmService(),
      );
      final existing = Source(
        id: 'src-1',
        title: 'T',
        type: SourceType.pdf,
        content: 'original content',
        studentId: 's1',
        extractedText: 'extracted text here',
        generatedQuestionIds: ['q-old-1'],
      );
      await sourceRepo.create(existing);

      final result = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      // The stale bank must not be touched when regeneration yields nothing.
      expect(questionRepo.deletedKeys, isEmpty);
      final stored = sourceRepo.getStored('src-1');
      expect(stored, isNotNull);
      expect(stored!.generatedQuestionIds, ['q-old-1']);
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, isNotEmpty);
    });
  });

  // --- reprocess metadata preservation (issue #481) ---
  // Reprocessing must not overwrite the stored row with a fresh default
  // Source: topic/syllabus links, createdAt, topicConfidence, contentHash,
  // generated-id bookkeeping and figures survive a reprocess whose
  // classification/question stages are skipped or fail to match.
  group('ContentPipeline reprocess metadata preservation (#481)', () {
    Source existingSource() => Source(
          id: 'src-481',
          title: 'Original',
          type: SourceType.pdf,
          content: 'original content',
          subjectId: 'sub-1',
          topicId: 'topic-42',
          syllabusId: 'syl-7',
          sourceUrl: 'https://example.com/notes',
          studentId: 's1',
          language: 'en',
          extractedText: 'extracted text here',
          generatedQuestionIds: const ['q-old-1', 'q-old-2'],
          generatedFlashcardIds: const ['fc-1'],
          generatedStudyGuideId: 'guide-1',
          generatedConceptMapId: 'map-1',
          createdAt: DateTime(2024, 3, 4, 5, 6, 7),
          contentHash: 'hash-original',
          topicConfidence: '0.87',
          figuresJson: 'FIGURES_JSON',
        );

    ContentPipeline pipelineWith(FakeSourceRepository sourceRepo) =>
        buildPipeline(
          docExtractor: FakeDocumentExtractor(ExtractionResult(
            text: 'extracted text here',
            extractionMethod: 'pdf_text_direct',
          )),
          chunked: FakeChunkedContentProcessor(
            ClassificationResult(topicId: '', confidence: 0),
          ),
          sourceRepo: sourceRepo,
          topicRepo: FakeTopicRepository([]),
          webScraper: FakeWebScraper(
            Result.success(ScrapedPage(
              content: '',
              metadata: const PageMetadata(),
            )),
          ),
        );

    test('preserves metadata when classification and questions are skipped',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = pipelineWith(sourceRepo);
      final existing = existingSource();
      await sourceRepo.create(existing);

      final result = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: false,
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored('src-481')!;
      expect(stored.topicId, 'topic-42');
      expect(stored.syllabusId, 'syl-7');
      expect(stored.createdAt, existing.createdAt);
      expect(stored.topicConfidence, '0.87');
      expect(stored.contentHash, 'hash-original');
      expect(stored.generatedQuestionIds, ['q-old-1', 'q-old-2']);
      expect(stored.generatedFlashcardIds, ['fc-1']);
      expect(stored.generatedStudyGuideId, 'guide-1');
      expect(stored.generatedConceptMapId, 'map-1');
      expect(stored.figuresJson, 'FIGURES_JSON');
      expect(stored.processingStatus, ProcessingStatus.completed.name);
    });

    test('preserves topic when classification fails to match', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = pipelineWith(sourceRepo);
      final existing = existingSource();
      await sourceRepo.create(existing);

      final result = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        // The fake LLM answer matches no possible topic, so the
        // classification stage must leave the stored topic link alone.
        possibleTopics: const ['Biology'],
        generateQuestions: false,
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored('src-481')!;
      expect(stored.topicId, 'topic-42');
      expect(stored.topicConfidence, '0.87');
      expect(stored.syllabusId, 'syl-7');
    });
  });

  // --- reprocess slide-deck idempotency (issue #1095) ---
  // SlideDeckGenerator persists every chapter and the TOC as new lessons and
  // LessonRepository has no delete API, so a default-on reprocess would
  // append a second permanent deck for the same topic on each run.
  group('ContentPipeline reprocess slide-deck idempotency (#1095)', () {
    test('reprocessing the same source twice persists no extra deck',
        () async {
      final sourceRepo = FakeSourceRepository();
      final generator = FakeSlideDeckGenerator(Result.success([]));
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        slideDeckGenerator: generator,
      );
      final existing = Source(
        id: 'src-deck',
        title: 'T',
        type: SourceType.pdf,
        content: 'original content',
        studentId: 's1',
        extractedText: 'extracted text here',
        topicId: 'topic-1',
      );
      await sourceRepo.create(existing);

      final first = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      expect(first.isSuccess, isTrue);
      final second = await pipeline.reprocessSource(
        first.data!,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(second.isSuccess, isTrue);
      // The topic is kept across reprocess (#1898): with the old default-on
      // stage this was 1 then 2, i.e. a duplicated deck per run.
      expect(generator.calls, 0);
      // A successful run must not report a slide-deck problem it does not
      // have (no-topic skip used to land in errorMessage).
      expect(second.data!.errorMessage, isEmpty);
      expect(second.data!.extractionMeta.contains('slideDeckGeneration'),
          isFalse);
    });
  });

  // --- reprocess text reuse (issue #3335) ---
  // Reprocessing a source that already has extracted text must use that text
  // as plain text, never re-run media extraction (OCR/ASR) on it, and a failed
  // run must never erase readable material that is already stored.
  group('ContentPipeline reprocess text reuse (#3335)', () {
    test('reprocessing an image source reuses stored text instead of OCR',
        () async {
      final ocrEngine = ThrowingOcrEngine();
      final docExtractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: OcrExtractor(
          mode: OcrMode.fast,
          modelId: 'fake-model',
          localeName: 'en',
          mlKitEngine: ocrEngine,
          llmEngine: ocrEngine,
        ),
        pdfExtractor: FakePdfExtractor(),
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );
      addTearDown(docExtractor.dispose);
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: docExtractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );
      final existing = Source(
        id: 'src-img',
        title: 'Image with OCR text',
        type: SourceType.image,
        content: 'file:///tmp/x.png',
        contentHash: 'original-hash',
        studentId: 's1',
        extractedText: 'Readable OCR text',
        chunks: 'stored-chunks',
        extractionMeta: '{"pageCount":3}',
      );
      await sourceRepo.create(existing);

      final result = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      expect(ocrEngine.calls, 0);
      final stored = sourceRepo.getStored('src-img')!;
      expect(stored.extractedText, 'Readable OCR text');
      // The original media payload and its hash survive the reuse run.
      expect(stored.content, 'file:///tmp/x.png');
      expect(stored.contentHash, 'original-hash');
      expect(stored.type, SourceType.image);
      // Reprocess keeps the slide-deck stage off by default (#1095): each run
      // would append another permanent deck, and with no topic it would only
      // record a skip problem into a successful source's errorMessage.
      expect(stored.extractionMeta, '{"pageCount":3}');
    });

    test('a failed extraction on an existing source keeps stored text/chunks',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: '',
          extractionMethod: 'image_ocr_unavailable',
          errorMessage: 'OCR failed',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );
      await sourceRepo.create(Source(
        id: 'src-fail',
        title: 'T',
        type: SourceType.image,
        content: 'file:///tmp/x.png',
        studentId: 's1',
        extractedText: 'keep this text',
        chunks: 'keep these chunks',
      ));

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'file:///tmp/x.png',
        type: SourceType.image,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        existingSourceId: 'src-fail',
        pickedFilePath: '/tmp/x.png',
      );

      expect(result.isFailure, isTrue);
      final stored = sourceRepo.getStored('src-fail')!;
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.extractedText, 'keep this text');
      expect(stored.chunks, 'keep these chunks');
    });
  });

  // --- cancel integrity (issue #1770) ---
  // Cancelling during question generation must not persist the partial
  // bank or delete the old bank: old ids stay linked and the source is
  // marked failed instead of left in a non-terminal status.
  group('ContentPipeline cancel integrity (#1770)', () {
    test(
        'cancel after first batch keeps all old questions referenced '
        'and undeleted', () async {
      final questionRepo = RecordingQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final chunked = CancellingChunkedQuestionsProcessor();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'chunk one text'),
            SourceChunk(chunkIndex: 1, text: 'chunk two text'),
          ],
        )),
        chunked: chunked,
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        questionRepository: questionRepo,
      );
      chunked.onGenerateQuestions = pipeline.cancel;

      const oldIds = ['q-old-1', 'q-old-2', 'q-old-3'];
      final existing = Source(
        id: 'src-1',
        title: 'T',
        type: SourceType.pdf,
        content: 'original content',
        studentId: 's1',
        extractedText: 'extracted text here',
        generatedQuestionIds: oldIds,
      );
      await sourceRepo.create(existing);

      final result = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('cancelled'));
      // No old question may be deleted by the cancelled reprocess.
      expect(questionRepo.deletedKeys, isEmpty);
      final stored = sourceRepo.getStored('src-1');
      expect(stored, isNotNull);
      expect(stored!.generatedQuestionIds, oldIds);
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, contains('cancelled'));
    });

    test('cancel with no old bank does not link the partial bank',
        () async {
      final questionRepo = RecordingQuestionRepository();
      final sourceRepo = FakeSourceRepository();
      final chunked = CancellingChunkedQuestionsProcessor();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'chunk one text'),
            SourceChunk(chunkIndex: 1, text: 'chunk two text'),
          ],
        )),
        chunked: chunked,
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        questionRepository: questionRepo,
      );
      chunked.onGenerateQuestions = pipeline.cancel;

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('cancelled'));
      expect(questionRepo.deletedKeys, isEmpty);
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.generatedQuestionIds, isEmpty);
      expect(stored.processingStatus, ProcessingStatus.failed.name);
    });
  });

  // --- failure-handler integrity (issue #339) ---
  // A late-stage throw must persist the staged extraction artefacts with a
  // failed status instead of rewriting the pristine source.
  group('ContentPipeline failure integrity (#339)', () {
    test('late-stage failure preserves staged extraction artefacts', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'chunk one text'),
            SourceChunk(chunkIndex: 1, text: 'chunk two text'),
          ],
        )),
        chunked: ThrowingSummaryChunkedProcessor(),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isFailure, isTrue);
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, isNotEmpty);
      // The extraction stage save must survive the later summary failure.
      expect(stored.extractedText, 'extracted text');
      expect(stored.chunks, isNotEmpty);
    });
  });

  // --- syllabus link integrity (issue #340) ---
  // A topic that was created but never linked to the subject must not be
  // reported as an extracted topic.
  group('ContentPipeline syllabus link integrity (#340)', () {
    test('excludes topics whose subject link fails', () async {
      final topicRepo = StoringTopicRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService('["Algebra"]'),
        sourceRepository: FakeSourceRepository(),
        topicRepository: topicRepo,
        questionRepository: FakeQuestionRepository(),
        subjectRepository: FailingLinkSubjectRepository(),
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'syllabus text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      // The topic row was created but the subject link failed, so no id
      // may be reported back or stored on the source.
      expect(topicRepo.stored, hasLength(1));
      expect(result.data!.topicId, isEmpty);
    });
  });

  // --- syllabus intent carried separately from the extraction type (#2605) ---
  group('ContentPipeline syllabus mode (#2605)', () {
    ContentPipeline buildPipeline({
      required StoringTopicRepository topicRepo,
      required SubjectRepository subjectRepo,
    }) =>
        ContentPipeline(
          llmService: FakeLlmService('["Algebra"]'),
          sourceRepository: FakeSourceRepository(),
          topicRepository: topicRepo,
          questionRepository: FakeQuestionRepository(),
          subjectRepository: subjectRepo,
          documentExtractor: FakeDocumentExtractor(ExtractionResult(
            text: 'syllabus text from OCR',
            extractionMethod: 'mlkit_ocr',
          )),
          webScraper: FakeWebScraper(
            Result.success(ScrapedPage(
              content: '',
              metadata: const PageMetadata(),
            )),
          ),
          chunkedProcessor: FakeChunkedContentProcessor(
            ClassificationResult(topicId: '', confidence: 0),
          ),
          transcriptionModelId: 'm',
          localeName: 'en',
        );

    test('image type with syllabusMode still extracts syllabus topics',
        () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = RecordingLinkSubjectRepository();
      final pipeline =
          buildPipeline(topicRepo: topicRepo, subjectRepo: subjectRepo);

      // An image keeps SourceType.image so OCR runs; the syllabus intent
      // arrives as a separate flag and still drives topic extraction.
      final result = await pipeline.processFullPipeline(
        title: 'Syllabus photo',
        content: 'file:///tmp/photo.jpg',
        type: SourceType.image,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        syllabusMode: true,
        pickedFilePath: '/tmp/photo.jpg',
      );

      expect(result.isSuccess, isTrue);
      expect(topicRepo.stored, hasLength(1));
      expect(subjectRepo.links, hasLength(1));
      expect(result.data!.topicId, isNotEmpty);
    });

    test('image type without syllabusMode does not extract syllabus topics',
        () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = RecordingLinkSubjectRepository();
      final pipeline =
          buildPipeline(topicRepo: topicRepo, subjectRepo: subjectRepo);

      final result = await pipeline.processFullPipeline(
        title: 'Plain photo',
        content: 'file:///tmp/photo.jpg',
        type: SourceType.image,
        studentId: 's1',
        subjectId: 'sub1',
        // An existing topic keeps this on the classification path: the
        // subject has topics, so no topic suggestion runs (#3946) and a
        // wrongly-entered syllabus extraction would still be caught.
        possibleTopics: const ['Biology'],
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        pickedFilePath: '/tmp/photo.jpg',
      );

      expect(result.isSuccess, isTrue);
      expect(topicRepo.stored, isEmpty);
      expect(subjectRepo.links, isEmpty);
      expect(
        result.data!.extractionMeta,
        isNot(contains('syllabusTopicExtraction')),
      );
    });
  });

  group('ContentPipeline topic auto-creation failures', () {
    late Directory hiveDir;

    // The topic helpers instantiate a real SubjectRepository inline, so
    // Hive must be initialized (with adapters) for its init() to succeed.
    // Otherwise the pre-fix code would also fall back to '' via its
    // catch block and the phantom-topic-id regression could not be
    // distinguished from the fix.
    setUpAll(() async {
      Hive.registerAdapter(SubjectAdapter());
      Hive.registerAdapter(TopicAdapter());
      hiveDir = await Directory.systemTemp.createTemp(
        'content_pipeline_topic_test_',
      );
      Hive.init(hiveDir.path);
    });

    tearDownAll(() async {
      await Hive.close();
      await hiveDir.delete(recursive: true);
    });

    test('leaves topicId empty when classified-topic auto-creation fails',
        () async {
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'chunk one text'),
        SourceChunk(chunkIndex: 1, text: 'chunk two text'),
      ];
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: chunks,
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FailingCreateTopicRepository(),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
      );

      expect(result.isSuccess, isTrue);
      // The failed topic create must not leave a dangling topic id on
      // the source (the classified topic did not exist and could not
      // be auto-created).
      expect(result.data!.topicId, isEmpty);
    });

    test('leaves topicId empty when single-chunk topic auto-creation fails',
        () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FailingCreateTopicRepository(),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        // The fake LLM answers "llm-response", which matches "llm".
        possibleTopics: ['llm'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isEmpty);
    });

    test('leaves topicId empty when syllabus topic auto-creation fails',
        () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FailingCreateTopicRepository(),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      // The fake LLM response is not valid JSON, so topic extraction fails
      // honestly (#2234) instead of guessing names; no topic id may be
      // returned for it.
      expect(result.data!.topicId, isEmpty);
    });

    test('reprocessing a syllabus twice creates no duplicate topics',
        () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = SubjectRepository();
      await subjectRepo.init();
      await subjectRepo.create(Subject(id: 'sub1', name: 'Maths'));
      final pipeline = ContentPipeline(
        llmService: FakeLlmService('["Algebra", "Geometry"]'),
        sourceRepository: FakeSourceRepository(),
        topicRepository: topicRepo,
        questionRepository: FakeQuestionRepository(),
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'syllabus text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final first = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'syllabus content v1',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(first.isSuccess, isTrue);
      expect(topicRepo.stored, hasLength(2));
      final subjectAfterFirst = await subjectRepo.get('sub1');
      expect(subjectAfterFirst.isSuccess, isTrue);
      expect(subjectAfterFirst.data, isNotNull);
      expect(subjectAfterFirst.data!.topicIds, hasLength(2));

      final second = await pipeline.reprocessSource(
        first.data!,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(second.isSuccess, isTrue);
      // No new topics may be created and the subject link list must not
      // grow; the reprocess reuses the existing normalized-title matches.
      expect(topicRepo.stored, hasLength(2));
      final subjectAfterSecond = await subjectRepo.get('sub1');
      expect(subjectAfterSecond.isSuccess, isTrue);
      expect(subjectAfterSecond.data, isNotNull);
      expect(subjectAfterSecond.data!.topicIds, hasLength(2));
      expect(second.data!.topicId, first.data!.topicId);
    });
  });

  group('ContentPipeline syllabus topic extraction (#2234)', () {
    Future<Result<Source>> runSyllabusPipeline(
      String llmReply, {
      required TopicRepository topicRepo,
    }) {
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(llmReply),
        sourceRepository: FakeSourceRepository(),
        topicRepository: topicRepo,
        questionRepository: FakeQuestionRepository(),
        subjectRepository: RecordingSubjectRepository(),
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'syllabus text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      return pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
    }

    void expectSurfacedExtractionFailure(Result<Source> result) {
      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isEmpty);
      // The extraction-meta marker is the logic contract; the student-visible
      // message is localized (en here), never a hardcoded literal.
      expect(
        result.data!.extractionMeta,
        contains('syllabusTopicExtractionFailed'),
      );
      expect(
        result.data!.errorMessage,
        contains(lookupAppLocalizations(const Locale('en'))
            .pipelineErrorSyllabusTopicExtractionFailed),
      );
    }

    test('a prose reply creates no topics and records a stage problem',
        () async {
      final topicRepo = StoringTopicRepository();
      final result = await runSyllabusPipeline(
        'Here are the topics:\n1. Algebra\n- Geometry',
        topicRepo: topicRepo,
      );

      expect(topicRepo.stored, isEmpty);
      expectSurfacedExtractionFailure(result);
    });

    test('markdown bullets create no topics and record a stage problem',
        () async {
      final topicRepo = StoringTopicRepository();
      final result = await runSyllabusPipeline(
        '- Algebra\n- Geometry',
        topicRepo: topicRepo,
      );

      expect(topicRepo.stored, isEmpty);
      expectSurfacedExtractionFailure(result);
    });

    test('a bracketed reply with a trailing comma creates no topics',
        () async {
      final topicRepo = StoringTopicRepository();
      final result = await runSyllabusPipeline(
        '["Algebra", "Geometry",]',
        topicRepo: topicRepo,
      );

      expect(topicRepo.stored, isEmpty);
      expectSurfacedExtractionFailure(result);
    });

    test('a listed topic that cannot be persisted records a stage problem',
        () async {
      // #3714: valid names were listed, but every create failed - the
      // source must not finish as a clean success with zero topics.
      final topicRepo = FailingSyllabusTopicRepository();
      final result = await runSyllabusPipeline(
        '["Algebra", "Geometry"]',
        topicRepo: topicRepo,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isEmpty);
      expect(
        result.data!.extractionMeta,
        contains('syllabusTopicExtractionFailed'),
      );
      expect(
        result.data!.errorMessage,
        contains(lookupAppLocalizations(const Locale('en'))
            .pipelineErrorSyllabusTopicExtractionFailed),
      );
    });

    test('an empty JSON array is a clean no-topics result', () async {
      final topicRepo = StoringTopicRepository();
      final result = await runSyllabusPipeline('[]', topicRepo: topicRepo);

      expect(result.isSuccess, isTrue);
      expect(topicRepo.stored, isEmpty);
      expect(result.data!.topicId, isEmpty);
      expect(
        result.data!.errorMessage,
        isNot(contains(lookupAppLocalizations(const Locale('en'))
            .pipelineErrorSyllabusTopicExtractionFailed)),
      );
      expect(
        result.data!.extractionMeta,
        isNot(contains('syllabusTopicExtractionFailed')),
      );
    });
  });

  // --- topic suggestion when the subject has no topics (#3946) ---
  group('ContentPipeline topic suggestion (#3946)', () {
    Future<Result<Source>> runPipeline({
      required String llmReply,
      required FakeChunkedContentProcessor chunked,
      required StoringTopicRepository topicRepo,
      required RecordingSubjectRepository subjectRepo,
    }) {
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(llmReply),
        sourceRepository: FakeSourceRepository(),
        topicRepository: topicRepo,
        questionRepository: FakeQuestionRepository(),
        subjectRepository: subjectRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'photosynthesis notes',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: chunked,
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      return pipeline.processFullPipeline(
        title: 'Material T',
        content: 'some material content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 'sub1',
        possibleTopics: const [],
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
    }

    test('proposes topics and links questions when none exist', () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = RecordingSubjectRepository();
      final result = await runPipeline(
        llmReply: '["Algebra", "Geometry"]',
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Algebra', confidence: 0.9),
        ),
        topicRepo: topicRepo,
        subjectRepo: subjectRepo,
      );

      expect(result.isSuccess, isTrue);
      expect(topicRepo.stored, hasLength(1));
      expect(topicRepo.stored.single.title, 'Algebra');
      expect(topicRepo.stored.single.subjectId, 'sub1');
      expect(subjectRepo.linkedTopicIds, [topicRepo.stored.single.id]);
      expect(result.data!.topicId, topicRepo.stored.single.id);
      expect(
        result.data!.extractionMeta,
        isNot(contains('topicSuggestionFailed')),
      );
    });

    test('links the first proposal when the classifier declines', () async {
      final topicRepo = StoringTopicRepository();
      final result = await runPipeline(
        llmReply: '["Algebra", "Geometry"]',
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        topicRepo: topicRepo,
        subjectRepo: RecordingSubjectRepository(),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isNotEmpty);
      expect(topicRepo.stored.single.title, 'Algebra');
    });

    test('an unparsable proposal records a stage problem', () async {
      final topicRepo = StoringTopicRepository();
      final result = await runPipeline(
        llmReply: 'Here are the topics:\n1. Algebra',
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        topicRepo: topicRepo,
        subjectRepo: RecordingSubjectRepository(),
      );

      expect(result.isSuccess, isTrue);
      expect(topicRepo.stored, isEmpty);
      expect(result.data!.topicId, isEmpty);
      expect(result.data!.extractionMeta, contains('topicSuggestionFailed'));
      expect(
        result.data!.errorMessage,
        contains(lookupAppLocalizations(const Locale('en'))
            .pipelineErrorTopicSuggestionFailed),
      );
    });
  });

  // --- syllabus intent without a subject (#3982) ---
  group('ContentPipeline syllabus without subject (#3982)', () {
    Future<Result<Source>> runPipeline({
      required String llmReply,
      required String subjectId,
    }) {
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(llmReply),
        sourceRepository: FakeSourceRepository(),
        topicRepository: StoringTopicRepository(),
        questionRepository: FakeQuestionRepository(),
        subjectRepository: RecordingSubjectRepository(),
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'syllabus text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      return pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.pdf,
        syllabusMode: true,
        studentId: 's1',
        subjectId: subjectId,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
    }

    test('records a stage problem when no subject is selected', () async {
      final result = await runPipeline(llmReply: '["Algebra"]', subjectId: '');

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isEmpty);
      expect(
        result.data!.extractionMeta,
        contains('syllabusTopicExtractionSkipped'),
      );
      expect(
        result.data!.errorMessage,
        contains(lookupAppLocalizations(const Locale('en'))
            .pipelineErrorSyllabusTopicExtractionSkipped),
      );
    });

    test('extracts topics normally when a subject is selected', () async {
      final result =
          await runPipeline(llmReply: '["Algebra"]', subjectId: 'sub1');

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, isNotEmpty);
      expect(
        result.data!.extractionMeta,
        isNot(contains('syllabusTopicExtractionSkipped')),
      );
    });
  });

  // --- #3782: unattributed material must be visible, not silently shared ---
  group('ContentPipeline unattributed topics (#3782)', () {
    FakeWebScraper webScraper() => FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        );

    test('syllabus without a subject records a skip stage problem', () async {
      final pipeline = buildPipeline(
        llmService: FakeLlmService('["Algebra", "Geometry"]'),
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'syllabus text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: StoringTopicRepository(),
        webScraper: webScraper(),
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: '',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      // The source keeps processing, but the skipped extraction is visible.
      expect(
        result.data!.extractionMeta,
        contains('syllabusTopicExtractionSkipped'),
      );
      expect(
        result.data!.errorMessage,
        contains(lookupAppLocalizations(const Locale('en'))
            .pipelineErrorSyllabusTopicExtractionSkipped),
      );
    });

    test('syllabus with a subject extracts topics and records no skip marker',
        () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = RecordingLinkSubjectRepository();
      final pipeline = buildPipeline(
        llmService: FakeLlmService('["Algebra"]'),
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'syllabus text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: topicRepo,
        subjectRepository: subjectRepo,
        webScraper: webScraper(),
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      // The extraction branch really ran: one topic created and linked.
      expect(topicRepo.stored, hasLength(1));
      expect(subjectRepo.links, hasLength(1));
      expect(result.data!.topicId, isNotEmpty);
      expect(
        result.data!.extractionMeta,
        isNot(contains('syllabusTopicExtractionSkipped')),
      );
    });

    test('questions persisted without a topic are counted on the source',
        () async {
      final questionRepo = CountingQuestionRepository();
      final pipeline = buildPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
        questionRepository: questionRepo,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      expect(questionRepo.createdQuestions, hasLength(2));
      expect(
        questionRepo.createdQuestions.every((q) => q.topicId.isEmpty),
        isTrue,
      );
      final meta = jsonDecode(result.data!.extractionMeta);
      expect(meta['questionGenerationWithoutTopic'], 2);
      expect(
        result.data!.errorMessage,
        contains(lookupAppLocalizations(const Locale('en'))
            .pipelineErrorQuestionGenerationWithoutTopic(2)),
      );
    });

    test('questions attributed to a topic do not record the marker',
        () async {
      final questionRepo = CountingQuestionRepository();
      final pipeline = buildPipeline(
        llmService: FakeLlmService(_questionBankJson(1)),
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([
          Topic(
            id: 'topic-1',
            subjectId: 'sub1',
            title: 'Biology',
            description: '',
            syllabusText: '',
          ),
        ]),
        webScraper: webScraper(),
        questionRepository: questionRepo,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-1');
      expect(questionRepo.createdQuestions, hasLength(1));
      expect(questionRepo.createdQuestions.single.topicId, 'topic-1');
      final meta = jsonDecode(result.data!.extractionMeta);
      expect(meta.containsKey('questionGenerationWithoutTopic'), isFalse);
    });

    test('chunked question generation counts every unattributed save',
        () async {
      final questionRepo = CountingQuestionRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'chunk one text'),
            SourceChunk(chunkIndex: 1, text: 'chunk two text'),
          ],
        )),
        chunked: MalformedItemChunkedProcessor(),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
        questionRepository: questionRepo,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      // The processor persists two valid, unique questions; the malformed
      // item and the duplicate are skipped.
      expect(questionRepo.createdQuestions, hasLength(2));
      final meta = jsonDecode(result.data!.extractionMeta);
      expect(meta['questionGenerationWithoutTopic'], 2);
    });
  });

  group('ContentPipeline multi-topic syllabus attribution (#3502)', () {
    ContentPipeline buildMultiTopicPipeline({
      required String llmReply,
      required StoringTopicRepository topicRepo,
      required RecordingLinkSubjectRepository subjectRepo,
      required FakeChunkedContentProcessor chunked,
      FakeSourceRepository? sourceRepo,
      QuestionRepository? questionRepository,
      LessonAgentService? lessonAgentService,
      FlashcardGenerator? flashcardGenerator,
    }) =>
        ContentPipeline(
          llmService: FakeLlmService(llmReply),
          sourceRepository: sourceRepo ?? FakeSourceRepository(),
          topicRepository: topicRepo,
          questionRepository: questionRepository ?? FakeQuestionRepository(),
          subjectRepository: subjectRepo,
          lessonAgentService: lessonAgentService,
          flashcardGenerator: flashcardGenerator,
          documentExtractor: FakeDocumentExtractor(ExtractionResult(
            text: 'syllabus text',
            extractionMethod: 'pdf_text_direct',
          )),
          webScraper: FakeWebScraper(
            Result.success(ScrapedPage(
              content: '',
              metadata: const PageMetadata(),
            )),
          ),
          chunkedProcessor: chunked,
          transcriptionModelId: 'm',
          localeName: 'en',
        );

    test('does not pin a 3-topic syllabus source or its questions to the first topic',
        () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = RecordingLinkSubjectRepository();
      final sourceRepo = FakeSourceRepository();
      final questionRepo = StoringQuestionRepository();
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'Algebra basics'),
        SourceChunk(chunkIndex: 1, text: 'Geometry basics'),
        SourceChunk(chunkIndex: 2, text: 'Calculus basics'),
      ];
      final chunked = MultiTopicChunkedProcessor(
        chunksToReturn: chunks,
        chunkTopics: const ['Algebra', 'Geometry', 'Calculus'],
      );
      final pipeline = buildMultiTopicPipeline(
        llmReply: '["Algebra","Geometry","Calculus"]',
        topicRepo: topicRepo,
        subjectRepo: subjectRepo,
        chunked: chunked,
        sourceRepo: sourceRepo,
        questionRepository: questionRepo,
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      // The source is not silently pinned to the first extracted topic.
      expect(stored.topicId, isEmpty);
      // Every extracted topic id is recorded on the source instead.
      final meta = jsonDecode(stored.extractionMeta) as Map<String, dynamic>;
      final recordedTopicIds =
          (meta['syllabusTopicIds'] as List<dynamic>).cast<String>();
      final byTitle = {for (final t in topicRepo.stored) t.title: t.id};
      expect(byTitle, hasLength(3));
      expect(recordedTopicIds, containsAll(byTitle.values));

      // Questions are attributed per chunk to the topic each chunk is about.
      final questionTopics =
          questionRepo.stored.values.map((q) => q.topicId).toList();
      expect(questionTopics, hasLength(3));
      expect(questionTopics, containsAll(byTitle.values));
      expect(
        questionTopics.where((id) => id == byTitle['Algebra']),
        hasLength(1),
      );
      expect(
        questionTopics.where((id) => id == byTitle['Geometry']),
        hasLength(1),
      );
      expect(
        questionTopics.where((id) => id == byTitle['Calculus']),
        hasLength(1),
      );
    });

    test('records multi-topic ambiguity instead of pinning lessons and flashcards to topic 1',
        () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = RecordingLinkSubjectRepository();
      final sourceRepo = FakeSourceRepository();
      final lesson = Lesson(
        id: 'lesson-1',
        subjectId: 'sub1',
        title: 'T',
        topicId: 'topic-1',
        generatedBy: GeneratedBy.ai,
        createdAt: DateTime(2024, 1, 1),
      );
      final lessonService = FakeLessonAgentService(lesson);
      final flashcardGenerator = FakeFlashcardGenerator(
        Result.success([
          Flashcard(
            id: 'fc-1',
            sourceId: 'src-x',
            topicId: 'topic-1',
            subjectId: 'sub-1',
            front: 'Front',
            back: 'Back',
            createdAt: DateTime(2024, 1, 1),
            updatedAt: DateTime(2024, 1, 1),
          ),
        ]),
      );
      final pipeline = buildMultiTopicPipeline(
        llmReply: '["Algebra","Geometry","Calculus"]',
        topicRepo: topicRepo,
        subjectRepo: subjectRepo,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        lessonAgentService: lessonService,
        flashcardGenerator: flashcardGenerator,
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateLessons: true,
        generateFlashcards: true,
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.topicId, isEmpty);
      // No lesson/flashcard is generated under one arbitrary topic.
      expect(lessonService.generateFromSourceCalls, 0);
      expect(flashcardGenerator.calls, 0);
      final meta = jsonDecode(stored.extractionMeta) as Map<String, dynamic>;
      expect(meta['lessonGenerationSkipped'], 'multiTopicSource');
      expect(meta['flashcardGenerationSkipped'], 'multiTopicSource');
    });

    test('a single-topic syllabus keeps its topic and generated artefacts', () async {
      final topicRepo = StoringTopicRepository();
      final subjectRepo = RecordingLinkSubjectRepository();
      final sourceRepo = FakeSourceRepository();
      final lesson = Lesson(
        id: 'lesson-1',
        subjectId: 'sub1',
        title: 'T',
        topicId: 'topic-1',
        generatedBy: GeneratedBy.ai,
        createdAt: DateTime(2024, 1, 1),
      );
      final lessonService = FakeLessonAgentService(lesson);
      final pipeline = buildMultiTopicPipeline(
        llmReply: '["Algebra"]',
        topicRepo: topicRepo,
        subjectRepo: subjectRepo,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        lessonAgentService: lessonService,
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'some syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateLessons: true,
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.topicId, topicRepo.stored.single.id);
      expect(lessonService.generateFromSourceCalls, 1);
      expect(stored.generatedLessonIds, ['lesson-1']);
    });
  });

  group('ContentPipeline.fetchAndScrapeUrl', () {
    test('delegates to the web scraper and returns the content', () async {
      final webScraper = FakeWebScraper(
        Result.success(ScrapedPage(
          content: 'scraped content',
          metadata: const PageMetadata(title: 'Scraped'),
        )),
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x'),
        ),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper,
      );

      final result = await pipeline.fetchAndScrapeUrl('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(result.data!.content, 'scraped content');
      // The metadata is preserved instead of being dropped (#2483).
      expect(result.data!.metadata.title, 'Scraped');
    });
  });

  group('ContentPipeline localization', () {
    ContentPipeline pipelineFor({String localeName = 'en', DocumentExtractor? docExtractor}) {
      return buildPipeline(
        docExtractor: docExtractor ??
            FakeDocumentExtractor(ExtractionResult(text: '', extractionMethod: 'x')),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        localeName: localeName,
      );
    }

    test('userFriendlyError returns localized English messages', () {
      final pipeline = pipelineFor();
      final l10n = lookupAppLocalizations(const Locale('en'));

      expect(pipeline.userFriendlyError(TimeoutException('timed out')),
          l10n.pipelineErrorTimeout);
      expect(pipeline.userFriendlyError(Exception('429 Too many requests')),
          l10n.pipelineErrorRateLimited);
      expect(pipeline.userFriendlyError(Exception('401 API key invalid')),
          l10n.pipelineErrorInvalidApiKey);
      expect(pipeline.userFriendlyError(Exception('404 Model not found')),
          l10n.pipelineErrorModelNotFound);
      expect(pipeline.userFriendlyError(FormatException('JSON parse error')),
          l10n.pipelineErrorMalformedResponse);
      expect(pipeline.userFriendlyError(Exception('Could not read pdf')),
          l10n.pipelineErrorUnreadableFile);
      // Duplicate uploads (#944) never leak the raw DUPLICATE:<id>:<title>
      // code; the existing title is named instead, colons included.
      expect(
        pipeline.userFriendlyError('DUPLICATE:src_1734:Chapter 5'),
        l10n.pipelineErrorDuplicateTitle('Chapter 5'),
      );
      expect(
        pipeline.userFriendlyError('DUPLICATE:src_1734:Chapter 5: Part 2'),
        l10n.pipelineErrorDuplicateTitle('Chapter 5: Part 2'),
      );
      expect(
        pipeline.userFriendlyError('DUPLICATE:src_1734:'),
        l10n.pipelineErrorDuplicate,
      );
      // Unknown errors pass through unchanged.
      expect(pipeline.userFriendlyError(Exception('boom')), 'Exception: boom');
    });

    test('userFriendlyError returns localized Spanish messages', () {
      final pipeline = pipelineFor(localeName: 'es');
      final l10n = lookupAppLocalizations(const Locale('es'));

      expect(pipeline.userFriendlyError(TimeoutException('timed out')),
          l10n.pipelineErrorTimeout);
      expect(pipeline.userFriendlyError(Exception('429 Too many requests')),
          l10n.pipelineErrorRateLimited);
      expect(pipeline.userFriendlyError(Exception('401 API key invalid')),
          l10n.pipelineErrorInvalidApiKey);
      expect(pipeline.userFriendlyError(Exception('404 Model not found')),
          l10n.pipelineErrorModelNotFound);
      expect(pipeline.userFriendlyError(FormatException('JSON parse error')),
          l10n.pipelineErrorMalformedResponse);
      expect(pipeline.userFriendlyError(Exception('Could not read pdf')),
          l10n.pipelineErrorUnreadableFile);
      expect(
        pipeline.userFriendlyError('DUPLICATE:src_1734:Chapter 5'),
        l10n.pipelineErrorDuplicateTitle('Chapter 5'),
      );
    });

    test('reports localized progress stage descriptions', () async {
      final stages = <String>[];
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
        onProgress: (status, description) => stages.add(description),
      );

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(stages, contains(l10n.pipelineStageExtracting));
      expect(stages, contains(l10n.pipelineStageSummarizing));
      expect(stages, contains(l10n.pipelineStageGeneratingQuestions));
      expect(stages, contains(l10n.pipelineStageValidatingQuestions));
      expect(stages, contains(l10n.pipelineStageComplete));
    });

    test('reports Spanish progress stage descriptions for the es locale',
        () async {
      final stages = <String>[];
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        localeName: 'es',
      );

      await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
        onProgress: (status, description) => stages.add(description),
      );

      expect(stages, contains('Extrayendo texto del contenido...'));
      expect(stages, contains('Generando resumen...'));
      expect(stages, contains('Generando preguntas del contenido...'));
      expect(stages, contains('Proceso completado'));
      // English-only stage descriptions no longer leak through.
      expect(stages, isNot(contains('Extracting text from content...')));
      expect(stages, isNot(contains('Generating summary...')));
      expect(stages, isNot(contains('Pipeline complete')));
    });

    test('persists and returns the localized failure message', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: ThrowingDocumentExtractor(),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        localeName: 'es',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      final l10n = lookupAppLocalizations(const Locale('es'));
      expect(result.isFailure, isTrue);
      expect(result.error, l10n.pipelineErrorTimeout);
      // #1099: the kind is classified from the raw TimeoutException before
      // localization, so retry logic never matches the es display string.
      expect(result.errorKind, ResultErrorKind.timeout);
      expect(result.errorKind!.isTransient, isTrue);
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, l10n.pipelineErrorTimeout);
    });

    test(
        'extraction failure is still returned when persisting the '
        'failed source fails', () async {
      final sourceRepo = FailFailedStatusSaveSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: ThrowingDocumentExtractor(),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        localeName: 'es',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      final l10n = lookupAppLocalizations(const Locale('es'));
      expect(result.isFailure, isTrue);
      expect(result.error, l10n.pipelineErrorTimeout);
      // The failed-status save was rejected, so the stored source never
      // reached the failed state — but the caller still gets the failure.
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus,
          isNot(ProcessingStatus.failed.name));
    });

    test('extraction failure stamps rateLimited kind before localization (#1099)',
        () async {
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: '',
          extractionMethod: 'asr_failed',
          errorMessage: 'Whisper API error: 429 Too many requests',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.video,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(result.isFailure, isTrue);
      expect(result.error, l10n.pipelineErrorRateLimited);
      expect(result.errorKind, ResultErrorKind.rateLimited);
    });
  });

  // --- reprocess preservation, stage failure/skip surfacing, dedupe
  // ordering (#1898, #1901, #1903, #1849) ---
  group('ContentPipeline reprocess/stage surfacing (#1898,#1901,#1903,#1849)', () {
    Topic biologyTopic() => Topic(
          id: 'topic-1',
          subjectId: 'sub-1',
          title: 'Biology',
          description: '',
          syllabusText: '',
        );

    List<SourceChunk> twoChunks() => [
          SourceChunk(chunkIndex: 0, text: 'chunk one text'),
          SourceChunk(chunkIndex: 1, text: 'chunk two text'),
        ];

    FakeWebScraper webScraper() => FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        );

    test('plain reprocess preserves stored topic/syllabus/artefacts (#1898)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
      );
      final createdAt = DateTime(2024, 1, 2, 3, 4, 5);
      final existing = Source(
        id: 'src-1',
        title: 'T',
        type: SourceType.pdf,
        content: 'original content',
        subjectId: 'sub-1',
        topicId: 'topic-1',
        syllabusId: 'syl-1',
        studentId: 's1',
        extractedText: 'extracted text here',
        generatedQuestionIds: ['q-old'],
        generatedFlashcardIds: ['fc-old'],
        figuresJson: '{"sentinel":"figures"}',
        createdAt: createdAt,
      );
      await sourceRepo.create(existing);

      // No possibleTopics: classification cannot re-derive the topic.
      final result = await pipeline.reprocessSource(
        existing,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored('src-1')!;
      expect(stored.topicId, 'topic-1');
      expect(stored.syllabusId, 'syl-1');
      expect(stored.createdAt, createdAt);
      expect(stored.generatedQuestionIds, ['q-old']);
      expect(stored.generatedFlashcardIds, ['fc-old']);
      expect(stored.figuresJson, '{"sentinel":"figures"}');
    });

    test('reprocess via existingSourceId with empty topicId keeps stored '
        'topic (#1898)', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
      );
      await sourceRepo.create(Source(
        id: 'src-2',
        title: 'T',
        type: SourceType.pdf,
        content: 'original content',
        studentId: 's1',
        topicId: 'topic-9',
        syllabusId: 'syl-9',
        generatedFlashcardIds: ['fc-old'],
      ));

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'extracted text here',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        existingSourceId: 'src-2',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-9');
      expect(result.data!.syllabusId, 'syl-9');
      expect(result.data!.generatedFlashcardIds, ['fc-old']);
    });

    test('failing slide-deck and flashcard generators leave failure markers '
        '(#1901)', () async {
      final sourceRepo = FakeSourceRepository();
      final slideDeckGenerator =
          FakeSlideDeckGenerator(Result.failure('simulated slide failure'));
      final flashcardGenerator =
          FakeFlashcardGenerator(Result.failure('simulated flashcard failure'));
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: webScraper(),
        slideDeckGenerator: slideDeckGenerator,
        flashcardGenerator: flashcardGenerator,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateSlideDecks: true,
        generateFlashcards: true,
      );

      expect(slideDeckGenerator.calls, 1);
      expect(flashcardGenerator.calls, 1);
      // Partial-failure pattern (#825): run completes, but the failures
      // are persisted on the source instead of a clean success.
      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['slideDeckGenerationFailed'], isTrue);
      expect(meta['flashcardGenerationFailed'], isTrue);
      expect(stored.errorMessage, contains('Slide deck generation failed'));
      expect(stored.errorMessage, contains('Flashcard generation failed'));
      expect(stored.generatedFlashcardIds, isEmpty);
    });

    test('successful flashcards leave no failure marker (#1901)', () async {
      final sourceRepo = FakeSourceRepository();
      final flashcardGenerator = FakeFlashcardGenerator(
        Result.success([
          Flashcard(
            id: 'fc-1',
            sourceId: 'src-x',
            topicId: 'topic-1',
            subjectId: 'sub-1',
            front: 'Front',
            back: 'Back',
            createdAt: DateTime(2024, 1, 1),
            updatedAt: DateTime(2024, 1, 1),
          ),
        ]),
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: webScraper(),
        flashcardGenerator: flashcardGenerator,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateFlashcards: true,
      );

      expect(flashcardGenerator.calls, 1);
      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      expect(stored.generatedFlashcardIds, ['fc-1']);
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta.containsKey('flashcardGenerationFailed'), isFalse);
      expect(stored.errorMessage,
          isNot(contains('Flashcard generation failed')));
    });

    test('successful slide-deck generation leaves no failure marker '
        '(#2741)', () async {
      final sourceRepo = FakeSourceRepository();
      final slideDeckGenerator = FakeSlideDeckGenerator(
        Result.success([
          Lesson(
            id: 'deck-1',
            subjectId: 'sub-1',
            title: 'Biology Deck',
            topicId: 'topic-1',
            blocks: [],
            createdAt: DateTime(2024, 1, 1),
          ),
        ]),
      );
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: webScraper(),
        slideDeckGenerator: slideDeckGenerator,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateSlideDecks: true,
      );

      expect(slideDeckGenerator.calls, 1);
      expect(result.isSuccess, isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta.containsKey('slideDeckGenerationFailed'), isFalse);
      expect(meta.containsKey('slideDeckGenerationSkipped'), isFalse);
      expect(stored.errorMessage,
          isNot(contains('Slide deck generation')));
    });

    test('requested stages with empty topicId are skipped loudly, not '
        'silently completed (#1849)', () async {
      final sourceRepo = FakeSourceRepository();
      final lessonService = FakeLessonAgentService(null);
      final slideDeckGenerator = FakeSlideDeckGenerator(Result.success([]));
      final flashcardGenerator = FakeFlashcardGenerator(Result.success([]));
      final stages = <String>[];
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
        lessonAgentService: lessonService,
        slideDeckGenerator: slideDeckGenerator,
        flashcardGenerator: flashcardGenerator,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        // No possibleTopics and no topicId: topic stays empty.
        generateLessons: true,
        generateSlideDecks: true,
        generateFlashcards: true,
        onProgress: (status, description) => stages.add(description),
      );

      // Generators were never called, and that is visible rather than
      // a silent fully-successful completion.
      expect(lessonService.generateFromSourceCalls, 0);
      expect(slideDeckGenerator.calls, 0);
      expect(flashcardGenerator.calls, 0);
      expect(stages.any((s) => s.contains('skipped')), isTrue);
      final stored = sourceRepo.getStored(result.data!.id)!;
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['lessonGenerationSkipped'], 'noTopic');
      expect(meta['slideDeckGenerationSkipped'], 'noTopic');
      expect(meta['flashcardGenerationSkipped'], 'noTopic');
      expect(stored.errorMessage, contains('skipped'));
      expect(stored.errorMessage, contains('Flashcard generation skipped'));
    });

    test('requested stage with null generator is skipped loudly (#1849)',
        () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: webScraper(),
        // No flashcardGenerator supplied.
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateFlashcards: true,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.topicId, 'topic-1');
      final stored = sourceRepo.getStored(result.data!.id)!;
      final meta = jsonDecode(stored.extractionMeta);
      expect(meta['flashcardGenerationSkipped'], 'generatorUnavailable');
      expect(stored.errorMessage, contains('Flashcard generation skipped'));
    });

    test('invalid-then-valid same-text questions keep the valid one (#1903)',
        () async {
      final questionRepo = CountingQuestionRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        webScraper: webScraper(),
        chunkedProcessor: InvalidThenValidQuestionsProcessor(),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      // Only the valid occurrence persists; the later valid duplicate of
      // the persisted question is still dropped.
      expect(questionRepo.createdQuestions, hasLength(1));
      expect(questionRepo.createdQuestions.single.text.trim(),
          'same question?');
      expect(result.data!.generatedQuestionIds, hasLength(1));
    });
  });

  // --- extraction-error bail (issue: ingestion-media-url-stored-as-content) ---
  // When the extractor returns an error result (e.g. a bare URL that cannot be
  // scraped, or a missing transcript), the pipeline must halt before any
  // classify/summarize/question LLM stage runs, mark the source as failed, and
  // persist an empty `extractedText` so no URL is ever stored as content.
  group('ContentPipeline extraction error bails before LLM stages', () {
    test('returns failure, marks source failed, and skips LLM stages', () async {
      final errorResult = ExtractionResult(
        text: '',
        extractionMethod: 'web_no_content',
        errorMessage: 'This web URL could not be scraped for readable content.',
      );
      final docExtractor = FakeDocumentExtractor(errorResult);
      final chunked = FakeChunkedContentProcessor(
        ClassificationResult(topicId: '', confidence: 0),
      );
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: docExtractor,
        chunked: chunked,
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'https://example.com/article',
        type: SourceType.webPage,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateQuestions: true,
        generateLessons: true,
        generateSlideDecks: true,
        generateFlashcards: true,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('could not be scraped'));
      // The URL must never be persisted as extractedText.
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus, ProcessingStatus.failed.name);
      expect(stored.extractedText, isEmpty);
      // No downstream LLM stages should have been invoked.
      expect(chunked.classifyCalled, isFalse);
      expect(chunked.summarizeCalled, isFalse);
      expect(docExtractor.extractTextCalled, isTrue);
    });

    test('halts and persists youtube_transcript_missing without LLM calls',
        () async {
      final errorResult = ExtractionResult(
        text: '',
        extractionMethod: 'youtube_transcript_missing',
        errorMessage: 'No YouTube transcript was available',
      );
      final docExtractor = FakeDocumentExtractor(errorResult);
      final chunked = FakeChunkedContentProcessor(
        ClassificationResult(topicId: '', confidence: 0),
      );
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: docExtractor,
        chunked: chunked,
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        type: SourceType.video,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateQuestions: true,
      );

      expect(result.isFailure, isTrue);
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!);
      expect(stored, isNotNull);
      expect(stored!.processingStatus, ProcessingStatus.failed.name);
      expect(stored.extractedText, isEmpty);
      expect(stored.extractionMethod, 'youtube_transcript_missing');
      // No LLM stages should have run.
      expect(chunked.classifyCalled, isFalse);
      expect(chunked.summarizeCalled, isFalse);
    });
  });

  group('ContentPipeline validating stage & truncation surfacing (#2746,#2742)', () {
    ContentPipeline pipelineWithQuestions({
      required FakeSourceRepository sourceRepo,
      required QuestionRepository questionRepo,
      ExtractionResult? extraction,
    }) {
      return ContentPipeline(
        llmService: FakeLlmService(_questionBankJson(2)),
        sourceRepository: sourceRepo,
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(
          extraction ??
              ExtractionResult(
                text: 'extracted text',
                extractionMethod: 'pdf_text_direct',
              ),
        ),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );
    }

    Future<Result<Source>> run(
            ({ContentPipeline pipeline, bool generateQuestions}) args) =>
        args.pipeline.processFullPipeline(
          title: 'T',
          content: 'some content',
          type: SourceType.pdf,
          studentId: 's1',
          classificationModelId: 'm',
          summarizationModelId: 'm',
          generationModelId: 'm',
          generateQuestions: args.generateQuestions,
        );

    test('valid persisted questions stay pending, never approved (#2746/#3309)', () async {
      final sourceRepo = FakeSourceRepository();
      final questionRepo = StoringQuestionRepository();
      final pipeline = pipelineWithQuestions(
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      final result = await run((pipeline: pipeline, generateQuestions: true));

      expect(result.isSuccess, isTrue);
      expect(questionRepo.stored.length, 2);
      expect(
        questionRepo.stored.values
            .every((q) => q.validationStatus == ValidationStatus.pending),
        isTrue,
        reason: 'structurally valid questions keep pending: the key is '
            'unverified (#3309)',
      );
      final storedSource = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(storedSource.processingStatus, ProcessingStatus.completed.name);
    });

    test('human-approved question is not downgraded by the validating stage (#3309)', () async {
      final sourceRepo = FakeSourceRepository();
      final questionRepo = StoringQuestionRepository()..approveOnCreate = true;
      final pipeline = pipelineWithQuestions(
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      final result = await run((pipeline: pipeline, generateQuestions: true));

      expect(result.isSuccess, isTrue);
      expect(questionRepo.stored.length, 2);
      expect(
        questionRepo.stored.values.every(
          (q) => q.validationStatus == ValidationStatus.approved,
        ),
        isTrue,
        reason: 'structural validation must not revoke a human approval',
      );
      expect(
        questionRepo.stored.values.every(
          (q) => q.answerVerification == AnswerVerification.verified,
        ),
        isTrue,
      );
    });

    test('invalid persisted question (empty key) is flagged needs-review and the source does not silently complete (#2746)', () async {
      final sourceRepo = FakeSourceRepository();
      final questionRepo = StoringQuestionRepository()
        ..corruptAllKeysOnCreate = true;
      final pipeline = pipelineWithQuestions(
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      final result = await run((pipeline: pipeline, generateQuestions: true));

      expect(result.isFailure, isTrue);
      expect(
        questionRepo.stored.values.every(
          (q) => q.validationStatus == ValidationStatus.needsReview,
        ),
        isTrue,
        reason: 'empty-key persisted questions must be flagged needs-review',
      );
      final storedSource = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(storedSource.processingStatus, ProcessingStatus.failed.name);
      expect(storedSource.errorMessage, contains('failed validation'));
      final meta = jsonDecode(storedSource.extractionMeta);
      expect(meta['questionValidationRejectedCount'], 2);
    });

    test('partial validation failure annotates the source but completes (#2746)', () async {
      final sourceRepo = FakeSourceRepository();
      final questionRepo = StoringQuestionRepository()
        ..corruptKeyTexts.add('Question 1');
      final pipeline = pipelineWithQuestions(
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      final result = await run((pipeline: pipeline, generateQuestions: true));

      expect(result.isSuccess, isTrue);
      final statuses = questionRepo.stored.values
          .map((q) => (q.text, q.validationStatus))
          .toList();
      expect(
        statuses,
        contains(('Question 0', ValidationStatus.pending)),
      );
      expect(
        statuses,
        contains(('Question 1', ValidationStatus.needsReview)),
      );
      expect(result.data!.errorMessage, contains('flagged needs-review'));
      final storedSource = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(storedSource.processingStatus, ProcessingStatus.completed.name);
      final meta = jsonDecode(storedSource.extractionMeta);
      expect(meta['questionValidationNeedsReviewCount'], 1);
    });

    test('truncation note reaches the persisted source errorMessage (#2742)', () async {
      final sourceRepo = FakeSourceRepository();
      final pipeline = pipelineWithQuestions(
        sourceRepo: sourceRepo,
        questionRepo: StoringQuestionRepository(),
        extraction: ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          truncated: true,
          truncationNote:
              'Content truncated to 250000 characters (source exceeds token ceiling). Some material may be missing.',
        ),
      );

      final result = await run((pipeline: pipeline, generateQuestions: false));

      expect(result.isSuccess, isTrue);
      expect(
        result.data!.errorMessage,
        contains('Content truncated to 250000 characters'),
      );
      final storedSource = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(
        storedSource.errorMessage,
        contains('Content truncated to 250000 characters'),
      );
      expect(storedSource.processingStatus, ProcessingStatus.completed.name);
    });
  });

  group('ContentPipeline run serialisation (#2334)', () {
    ContentPipeline pipelineWithBlockingExtractor(
      BlockingDocumentExtractor extractor,
    ) {
      return buildPipeline(
        docExtractor: extractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );
    }

    test('a second run waits for the first run to finish', () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final pipeline = pipelineWithBlockingExtractor(extractor);

      final first = pipeline.processFullPipeline(
        title: 'First',
        content: 'content one',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      expect(extractor.calls, 1, reason: 'first run reached extraction');

      final second = pipeline.processFullPipeline(
        title: 'Second',
        content: 'content two',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      expect(
        extractor.calls,
        1,
        reason: 'the second run must not execute while the first is in flight',
      );

      gate.complete();
      await first;
      await second;
      expect(extractor.calls, 2);
    });

    test('a cancel issued for one run does not leak into the next run',
        () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final pipeline = pipelineWithBlockingExtractor(extractor);

      final first = pipeline.processFullPipeline(
        title: 'First',
        content: 'content one',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      expect(extractor.calls, 1);

      pipeline.cancel();

      // Queue a second run while the first is still blocked. It must not
      // clear the first run's cancellation (the shared-flag bug).
      final second = pipeline.processFullPipeline(
        title: 'Second',
        content: 'content two',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();

      gate.complete();
      final firstResult = await first;
      final secondResult = await second;

      final cancelledMessage =
          lookupAppLocalizations(const Locale('en')).pipelineErrorCancelled;
      expect(firstResult.isFailure, isTrue);
      expect(firstResult.error, cancelledMessage);
      expect(
        secondResult.error,
        isNot(cancelledMessage),
        reason: 'the next run starts with a fresh, un-cancelled state',
      );
    });

    test('cancelling a run persists a terminal failed status with a cancel '
        'message (#380, #1312)', () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: extractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final run = pipeline.processFullPipeline(
        title: 'Cancelled',
        content: 'content',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      expect(extractor.calls, 1);

      pipeline.cancel();
      gate.complete();
      final result = await run;

      final cancelledMessage =
          lookupAppLocalizations(const Locale('en')).pipelineErrorCancelled;
      expect(result.isFailure, isTrue);
      expect(result.error, cancelledMessage);
      // The source must not stay stuck at `extracting` with no message.
      final stored = sourceRepo.getStored(sourceRepo.lastCreatedId!)!;
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, contains(cancelledMessage));
    });

    test('a cancelled queued run is not revived when it starts (#484)',
        () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final pipeline = pipelineWithBlockingExtractor(extractor);

      final first = pipeline.processFullPipeline(
        title: 'First',
        content: 'content one',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      expect(extractor.calls, 1);

      // The second run is queued behind the first and cancelled while it
      // waits: starting it later must not clear that cancellation.
      final queuedToken = PipelineCancelToken();
      final second = pipeline.processFullPipeline(
        title: 'Second',
        content: 'content two',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        cancelToken: queuedToken,
      );
      pipeline.cancelRun(queuedToken);
      await pumpEventQueue();

      gate.complete();
      final firstResult = await first;
      final secondResult = await second;

      final cancelledMessage =
          lookupAppLocalizations(const Locale('en')).pipelineErrorCancelled;
      expect(firstResult.isSuccess, isTrue,
          reason: 'the in-flight run was not the cancelled one');
      expect(secondResult.isFailure, isTrue);
      expect(secondResult.error, cancelledMessage);
      expect(extractor.calls, 1,
          reason: 'the cancelled queued run never reached extraction');
    });

    test('cancelForSource cancels only the run that owns the deleted source',
        () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: extractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final deletedRun = pipeline.processFullPipeline(
        title: 'Deleted',
        content: 'content one',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      // The run announced the source it owns before extracting, so a
      // delete can find it while the run is in flight (#2602).
      final deletedSourceId = sourceRepo.lastCreatedId!;
      expect(extractor.calls, 1);

      final unrelatedRun = pipeline.processFullPipeline(
        title: 'Unrelated',
        content: 'content two',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();

      pipeline.cancelForSource(deletedSourceId);

      gate.complete();
      final deletedResult = await deletedRun;
      final unrelatedResult = await unrelatedRun;

      final cancelledMessage =
          lookupAppLocalizations(const Locale('en')).pipelineErrorCancelled;
      expect(deletedResult.isFailure, isTrue);
      expect(deletedResult.error, cancelledMessage);
      expect(unrelatedResult.isSuccess, isTrue,
          reason: 'the unrelated run for another source must complete');
    });

    test(
        'a queued reprocess of a deleted source is cancelled and stays deleted '
        '(#3371)', () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: extractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );
      final doomed = Source(
        id: 'src-doomed',
        title: 'Doomed',
        type: SourceType.document,
        content: 'doomed content',
        studentId: 'stu',
        contentHash: 'hash-doomed',
      );
      await sourceRepo.create(doomed);

      // A blocking run keeps the queue busy so the reprocess stays queued.
      final blocking = pipeline.processFullPipeline(
        title: 'Blocker',
        content: 'blocker',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      expect(extractor.calls, 1);

      final queued = pipeline.reprocessSource(
        doomed,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();

      // The student deletes the source while its reprocess waits in the queue.
      await sourceRepo.delete(doomed.id);
      pipeline.cancelForSource(doomed.id);

      gate.complete();
      await blocking;
      final queuedResult = await queued;

      final cancelledMessage =
          lookupAppLocalizations(const Locale('en')).pipelineErrorCancelled;
      expect(queuedResult.isFailure, isTrue);
      expect(queuedResult.error, cancelledMessage);
      expect(sourceRepo.getStored(doomed.id), isNull,
          reason: 'the deleted source must not be re-created by the queued run');
      expect(extractor.calls, 1,
          reason: 'the cancelled queued run never reached extraction');
    });

    test('deleting one source does not cancel a queued run for another '
        '(#3371)', () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: extractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );
      final deleted = Source(
        id: 'src-deleted',
        title: 'Deleted',
        type: SourceType.document,
        content: 'deleted content',
        studentId: 'stu',
        contentHash: 'hash-deleted',
      );
      final survivor = Source(
        id: 'src-survivor',
        title: 'Survivor',
        type: SourceType.document,
        content: 'survivor content',
        studentId: 'stu',
        contentHash: 'hash-survivor',
      );
      await sourceRepo.create(deleted);
      await sourceRepo.create(survivor);

      final blocking = pipeline.processFullPipeline(
        title: 'Blocker',
        content: 'blocker',
        type: SourceType.document,
        studentId: 'stu',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();

      final queuedForSurvivor = pipeline.reprocessSource(
        survivor,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();

      await sourceRepo.delete(deleted.id);
      pipeline.cancelForSource(deleted.id);

      gate.complete();
      await blocking;
      final survivorResult = await queuedForSurvivor;

      expect(survivorResult.isSuccess, isTrue,
          reason: 'cancelling one source must never abort another run');
      expect(sourceRepo.getStored(survivor.id), isNotNull);
    });

    test('a cancelled in-flight run does not re-save its deleted source '
        '(#3371)', () async {
      final gate = Completer<void>();
      final extractor = BlockingDocumentExtractor(gate);
      final sourceRepo = FakeSourceRepository();
      final pipeline = buildPipeline(
        docExtractor: extractor,
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        sourceRepo: sourceRepo,
        topicRepo: FakeTopicRepository([]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );
      final inFlight = Source(
        id: 'src-in-flight',
        title: 'In flight',
        type: SourceType.document,
        content: 'in-flight content',
        studentId: 'stu',
        contentHash: 'hash-in-flight',
      );
      await sourceRepo.create(inFlight);

      final run = pipeline.reprocessSource(
        inFlight,
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      await pumpEventQueue();
      expect(extractor.calls, 1);

      // The source is deleted while extraction is awaited; the cancel
      // checkpoint then persists a terminal state for a row that is gone.
      await sourceRepo.delete(inFlight.id);
      pipeline.cancelForSource(inFlight.id);

      gate.complete();
      final result = await run;

      final cancelledMessage =
          lookupAppLocalizations(const Locale('en')).pipelineErrorCancelled;
      expect(result.isFailure, isTrue);
      expect(result.error, cancelledMessage);
      expect(sourceRepo.getStored(inFlight.id), isNull,
          reason: 'the terminal cancel save must not re-create the deleted row');
    });
  });

  group('ContentPipeline syllabus precedence (#935)', () {
    test('second syllabus upload into subject with topics still extracts '
        'topics', () async {
      final topicRepo = StoringTopicRepository();
      topicRepo.stored.add(Topic(
        id: 'existing-algebra',
        subjectId: 'sub1',
        title: 'Algebra',
        description: '',
        syllabusText: '',
      ));
      final subjectRepo = RecordingSubjectRepository();
      final chunked = FakeChunkedContentProcessor(
        ClassificationResult(topicId: 'Algebra', confidence: 1.0),
      );
      final pipeline = buildPipeline(
        llmService: FakeLlmService('["Algebra", "Geometry"]'),
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'syllabus text v2',
          extractionMethod: 'pdf_text_direct',
        )),
        chunked: chunked,
        sourceRepo: FakeSourceRepository(),
        topicRepo: topicRepo,
        subjectRepository: subjectRepo,
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus T',
        content: 'second syllabus content',
        type: SourceType.syllabus,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        // UploadScreen passes the subject's existing topics here.
        possibleTopics: ['Algebra'],
      );

      expect(result.isSuccess, isTrue);
      // Syllabus extraction takes precedence over classifying against the
      // subject's existing topics; the only classification run is the
      // per-chunk attribution against the extracted syllabus topics (#3502).
      expect(chunked.classifyCalled, isTrue);
      // Geometry was newly extracted from the syllabus despite the subject
      // already having a topic.
      expect(topicRepo.stored.map((t) => t.title), contains('Geometry'));
      expect(topicRepo.stored, hasLength(2));
      final geometry =
          topicRepo.stored.singleWhere((t) => t.title == 'Geometry');
      expect(subjectRepo.linkedTopicIds, contains(geometry.id));
      // The existing Algebra topic is reused, not duplicated.
      expect(topicRepo.stored.where((t) => t.title == 'Algebra'), hasLength(1));
      // #3502: a multi-topic syllabus is no longer pinned to the first
      // extracted topic; every extracted id is recorded instead.
      expect(result.data!.topicId, isEmpty);
      final meta =
          jsonDecode(result.data!.extractionMeta) as Map<String, dynamic>;
      expect(
        (meta['syllabusTopicIds'] as List<dynamic>).cast<String>(),
        containsAll(['existing-algebra', geometry.id]),
      );
    });
  });

  group('ContentPipeline malformed chunked items (#936)', () {
    List<SourceChunk> twoChunks() => [
          SourceChunk(chunkIndex: 0, text: 'chunk one text'),
          SourceChunk(chunkIndex: 1, text: 'chunk two text'),
        ];

    FakeWebScraper webScraper() => FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        );

    test('malformed item mid-stream neither orphans nor duplicates earlier '
        'questions', () async {
      final questionRepo = CountingQuestionRepository();
      final pipeline = buildPipeline(
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: MalformedItemChunkedProcessor(),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
        questionRepository: questionRepo,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      // Only the two well-formed, unique questions are persisted; the
      // malformed item and the duplicate are skipped.
      expect(
        questionRepo.createdQuestions.map((q) => q.text),
        ['Good question one', 'Good question two'],
      );
      // The source links exactly the persisted ids - none orphaned.
      expect(
        result.data!.generatedQuestionIds,
        questionRepo.createdQuestions.map((q) => q.id).toList(),
      );
    });

    test('throwing chunk processor falls back and links fallback ids',
        () async {
      final questionRepo = CountingQuestionRepository();
      final llm = PromptCapturingLlmService(_questionBankJson(2));
      final pipeline = buildPipeline(
        llmService: llm,
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: ThrowingQuestionsChunkedProcessor(),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([]),
        webScraper: webScraper(),
        questionRepository: questionRepo,
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );

      expect(result.isSuccess, isTrue);
      expect(questionRepo.createdQuestions, hasLength(2));
      expect(
        result.data!.generatedQuestionIds,
        questionRepo.createdQuestions.map((q) => q.id).toList(),
      );
      // One bounded prompt per chunk, never the re-joined source (#3947).
      for (final text in ['chunk one text', 'chunk two text']) {
        expect(llm.prompts.where((p) => p.contains(text)), hasLength(1));
      }
      expect(
        llm.prompts.where((p) =>
            p.contains('chunk one text') && p.contains('chunk two text')),
        isEmpty,
      );
    });
  });

  group('ContentPipeline bounded lesson input (#939)', () {
    Topic biologyTopic() => Topic(
          id: 'topic-1',
          subjectId: 'sub1',
          title: 'Biology',
          description: '',
          syllabusText: '',
        );

    List<SourceChunk> twoChunks() => [
          SourceChunk(chunkIndex: 0, text: 'chunk one text'),
          SourceChunk(chunkIndex: 1, text: 'chunk two text'),
        ];

    test('lesson stage receives at most the per-call ceiling of source text',
        () async {
      final lessonService = CapturingLessonAgentService();
      final hugeText = 'x' * 20000;
      final pipeline = buildPipeline(
        lessonAgentService: lessonService,
        docExtractor: FakeDocumentExtractor(ExtractionResult(
          text: hugeText,
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        chunked: FakeChunkedContentProcessor(
          ClassificationResult(topicId: 'Biology', confidence: 1.0),
        ),
        sourceRepo: FakeSourceRepository(),
        topicRepo: FakeTopicRepository([biologyTopic()]),
        webScraper: FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'some content',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 'sub1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        possibleTopics: ['Biology'],
        generateLessons: true,
      );

      expect(result.isSuccess, isTrue);
      expect(lessonService.capturedSourceContent, isNotNull);
      expect(
        lessonService.capturedSourceContent!.length,
        LessonAgentService.maxSourceCharsPerLessonPrompt,
      );
      expect(
        lessonService.capturedSourceContent!.length,
        lessThan(hugeText.length),
      );
    });
  });

  // --- LLM question-field sanitisation (#2156) ---
  group('ContentPipeline malformed question fields (#2156)', () {
    List<SourceChunk> twoChunks() => [
          SourceChunk(chunkIndex: 0, text: 'chunk one text'),
          SourceChunk(chunkIndex: 1, text: 'chunk two text'),
        ];

    FakeWebScraper webScraper() => FakeWebScraper(
          Result.success(ScrapedPage(
            content: '',
            metadata: const PageMetadata(),
          )),
        );

    Future<Result<Source>> runPipeline(ContentPipeline pipeline) =>
        pipeline.processFullPipeline(
          title: 'T',
          content: 'some content',
          type: SourceType.pdf,
          studentId: 's1',
          classificationModelId: 'm',
          summarizationModelId: 'm',
          generationModelId: 'm',
          generateQuestions: true,
        );

    test('mistyped chunk fields are skipped and valid siblings kept', () async {
      final questionRepo = CountingQuestionRepository();
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        webScraper: webScraper(),
        chunkedProcessor: MalformedQuestionsProcessor(),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await runPipeline(pipeline);

      expect(result.isSuccess, isTrue);
      // The four malformed items create nothing; the valid sibling persists.
      expect(questionRepo.createdQuestions, hasLength(1));
      expect(questionRepo.createdQuestions.single.text, 'valid question');
    });

    test('no full-document fallback once a chunk persisted a question',
        () async {
      final llm = CountingLlmService();
      final pipeline = ContentPipeline(
        llmService: llm,
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: ThrowingOnSecondCreateQuestionRepository(),
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
          chunks: twoChunks(),
        )),
        webScraper: webScraper(),
        chunkedProcessor: ChunkedQuestionsProcessor(),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await runPipeline(pipeline);

      expect(result.isSuccess, isTrue);
      expect(
        llm.calls,
        0,
        reason: 'the whole-document fallback must not run once questions '
            'from earlier chunks are persisted',
      );
      expect(result.data!.generatedQuestionIds, hasLength(1));
    });

    test('single-call path skips non-map and mistyped items, keeps valid ones',
        () async {
      final questionRepo = CountingQuestionRepository();
      final response = jsonEncode([
        {
          'text': 'valid one',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
          'explanation': 'e',
        },
        42,
        {
          'text': 'bad options',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': [1, 2],
          'explanation': 'e',
        },
        {
          'text': 'bad explanation',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
          'explanation': 42,
        },
      ]);
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(response),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: webScraper(),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await runPipeline(pipeline);

      expect(result.isSuccess, isTrue);
      expect(questionRepo.createdQuestions, hasLength(1));
      expect(questionRepo.createdQuestions.single.text, 'valid one');
    });

    test('wrapper object form is decoded through the shared codec', () async {
      final questionRepo = CountingQuestionRepository();
      final response = jsonEncode({
        'questions': [
          {
            'text': 'wrapped question',
            'type': 'singleChoice',
            'correctAnswer': 'a',
            'options': ['a', 'b'],
            'explanation': 'e',
          },
        ],
      });
      final pipeline = ContentPipeline(
        llmService: FakeLlmService(response),
        sourceRepository: FakeSourceRepository(),
        topicRepository: FakeTopicRepository([]),
        questionRepository: questionRepo,
        documentExtractor: FakeDocumentExtractor(ExtractionResult(
          text: 'extracted text',
          extractionMethod: 'pdf_text_direct',
        )),
        webScraper: webScraper(),
        chunkedProcessor: FakeChunkedContentProcessor(
          ClassificationResult(topicId: '', confidence: 0),
        ),
        transcriptionModelId: 'm',
        localeName: 'en',
      );

      final result = await runPipeline(pipeline);

      expect(result.isSuccess, isTrue);
      expect(questionRepo.createdQuestions, hasLength(1));
      expect(questionRepo.createdQuestions.single.text, 'wrapped question');
    });
  });

  group('ContentPipeline batch regressions', () {
    Future<Result<Source>> run(
      ContentPipeline pipeline, {
      SourceType type = SourceType.pdf,
      String content = 'some content',
      String subjectId = '',
      bool generateQuestions = true,
      bool generateSlideDecks = false,
      String topicId = '',
    }) =>
        pipeline.processFullPipeline(
          title: 'T',
          content: content,
          type: type,
          studentId: 's1',
          subjectId: subjectId,
          topicId: topicId,
          classificationModelId: 'm',
          summarizationModelId: 'm',
          generationModelId: 'm',
          generateQuestions: generateQuestions,
          generateSlideDecks: generateSlideDecks,
        );

    ContentPipeline pipelineWith({
      required FakeSourceRepository sources,
      LlmService? llm,
      DocumentExtractor? extractor,
      FakeChunkedContentProcessor? chunked,
      FakeTopicRepository? topics,
      SubjectRepository? subjects,
      SlideDeckGenerator? deck,
    }) =>
        buildPipeline(
          docExtractor: extractor ??
              FakeDocumentExtractor(ExtractionResult(
                text: 'extracted text',
                extractionMethod: 'pdf_text_direct',
              )),
          chunked: chunked ??
              FakeChunkedContentProcessor(
                ClassificationResult(topicId: '', confidence: 0),
              ),
          sourceRepo: sources,
          topicRepo: topics ?? FakeTopicRepository([]),
          subjectRepository: subjects,
          slideDeckGenerator: deck,
          llmService: llm,
          webScraper: FakeWebScraper(Result.success(
            ScrapedPage(content: '', metadata: const PageMetadata()),
          )),
        );

    test('a first run without any usable question fails (#4199)', () async {
      final sources = FakeSourceRepository();
      final result = await run(
          pipelineWith(sources: sources, llm: FakeLlmService('[]')));

      expect(result.isFailure, isTrue);
      final stored = sources.getStored(sources.lastCreatedId!)!;
      expect(stored.processingStatus, ProcessingStatus.failed.name);
      expect(stored.errorMessage, isNotEmpty);
    });

    test('a retry keeps what the failed source already stored (#4146)',
        () async {
      final sources = FakeSourceRepository();
      final first = await run(
          pipelineWith(sources: sources, llm: FakeLlmService('[]')));
      expect(first.isFailure, isTrue);
      final id = sources.lastCreatedId!;
      final created = DateTime(2020);
      final seeded = sources.getStored(id)!;
      await sources.save(
        id,
        Source(
          id: id,
          title: seeded.title,
          type: seeded.type,
          content: seeded.content,
          studentId: 's1',
          contentHash: seeded.contentHash,
          processingStatus: ProcessingStatus.failed.name,
          extractedText: 'hello',
          generatedQuestionIds: ['q1'],
          createdAt: created,
        ),
      );

      await run(pipelineWith(
        sources: sources,
        extractor: ThrowingDocumentExtractor(),
      ));

      final stored = sources.getStored(id)!;
      expect(stored.extractedText, 'hello');
      expect(stored.generatedQuestionIds, ['q1']);
      expect(stored.createdAt, created);
    });

    test('a long syllabus is extracted in bounded windows (#4231)', () async {
      final llm = BoundedSyllabusLlmService();
      final topics = StoringTopicRepository();
      final syllabus = 'x' * 20000;
      final result = await run(
        pipelineWith(
          sources: FakeSourceRepository(),
          llm: llm,
          extractor: FakeDocumentExtractor(ExtractionResult(
            text: syllabus,
            extractionMethod: 'pdf_text_direct',
          )),
          chunked: WindowingChunkedProcessor(),
          topics: topics,
          subjects: RecordingSubjectRepository(),
        ),
        type: SourceType.syllabus,
        subjectId: 'sub1',
        generateQuestions: false,
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(llm.syllabusCalls, 7);
      expect(topics.stored.map((t) => t.title),
          containsAll(['Unit 1', 'Unit 7', 'shared topic']));
      expect(topics.stored, hasLength(8));
      expect(result.data!.extractionMeta,
          isNot(contains('syllabusTopicExtractionFailed')));
    });

    test('a failed topic read creates no syllabus topic (#1639)', () async {
      final topics = FailingReadTopicRepository();
      final result = await run(
        pipelineWith(
          sources: FakeSourceRepository(),
          llm: FakeLlmService('["Algebra"]'),
          topics: topics,
          subjects: RecordingSubjectRepository(),
        ),
        type: SourceType.syllabus,
        subjectId: 'sub1',
        generateQuestions: false,
      );

      expect(topics.stored, isEmpty);
      expect(result.data?.extractionMeta,
          contains('syllabusTopicExtractionFailed'));
    });

    test('slide deck lessons are linked to the source (#4110)', () async {
      final deck = FakeSlideDeckGenerator(Result.success([
        Lesson(
          id: 'toc',
          subjectId: '',
          title: 'Contents',
          topicId: 'bio',
          createdAt: DateTime(2026),
        ),
        Lesson(
          id: 'chapter-1',
          subjectId: '',
          title: 'One',
          topicId: 'bio',
          createdAt: DateTime(2026),
        ),
      ]));
      final result = await run(
        pipelineWith(sources: FakeSourceRepository(), deck: deck),
        topicId: 'bio',
        generateQuestions: false,
        generateSlideDecks: true,
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.data!.generatedLessonIds, ['toc', 'chapter-1']);
    });
  });
}

/// Builds a JSON array of [n] minimal, valid question objects for cap tests.
String _questionBankJson(int n) {
  final items = List.generate(n, (i) => jsonEncode({
        'text': 'Question $i',
        'type': 'singleChoice',
        'correctAnswer': 'a',
        'options': ['a', 'b'],
        'explanation': 'explanation $i',
      }));
  return '[${items.join(',')}]';
}

/// Chunked processor returning a malformed item between two valid ones and a
/// duplicate of the first, exercising the per-item guard (#936).
class MalformedItemChunkedProcessor extends FakeChunkedContentProcessor {
  MalformedItemChunkedProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  Map<String, dynamic> _valid(String text) => {
        'text': text,
        'type': 'singleChoice',
        'correctAnswer': 'a',
        'options': ['a', 'b'],
        'explanation': 'why $text',
      };

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    return [
      ChunkQuestionResult(
          questionData: _valid('Good question one'), chunkIndex: 0),
      ChunkQuestionResult(
        questionData: {
          'text': 'Broken question',
          'type': 42,
          'correctAnswer': 'a',
          'options': ['a', 'b'],
          'explanation': 'broken',
        },
        chunkIndex: 0,
      ),
      ChunkQuestionResult(
          questionData: _valid('Good question two'), chunkIndex: 1),
      ChunkQuestionResult(
          questionData: _valid('Good question one'), chunkIndex: 1),
    ];
  }
}

/// Chunked processor whose question generation throws outright, exercising
/// the single-call fallback merge path (#936).
class ThrowingQuestionsChunkedProcessor extends FakeChunkedContentProcessor {
  ThrowingQuestionsChunkedProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    throw StateError('simulated chunk processor failure');
  }
}

/// LessonAgentService stub capturing the source content handed to the lesson
/// stage so the per-call prompt ceiling can be asserted (#939).
class CapturingLessonAgentService extends FakeLessonAgentService {
  String? capturedSourceContent;

  CapturingLessonAgentService() : super(null);

  @override
  Future<Result<Lesson>> generateLessonFromSource({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    required String localeName,
    String feature = 'lesson_agent',
    String? taskType,
    String sourceId = '',
  }) async {
    capturedSourceContent = sourceContent;
    return Result.failure('captured for the prompt-bound assertion');
  }
}


/// Chunked processor returning mistyped question fields followed by one
/// valid question, exercising the per-item sanitisation (#2156).
class MalformedQuestionsProcessor extends FakeChunkedContentProcessor {
  MalformedQuestionsProcessor()
      : super(ClassificationResult(topicId: '', confidence: 0));

  @override
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    return [
      ChunkQuestionResult(
        chunkIndex: 0,
        questionData: {
          'text': 'string options',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': 'A,B',
          'explanation': 'e',
        },
      ),
      ChunkQuestionResult(
        chunkIndex: 0,
        questionData: {
          'text': 'numeric options',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': [1, 2],
          'explanation': 'e',
        },
      ),
      ChunkQuestionResult(
        chunkIndex: 1,
        questionData: {
          'text': 'numeric explanation',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
          'explanation': 42,
        },
      ),
      ChunkQuestionResult(
        chunkIndex: 1,
        questionData: {
          'text': 'mixed acceptable answers',
          'type': 'typedAnswer',
          'correctAnswer': 'ok',
          'acceptableAnswers': ['ok', 42],
          'explanation': 'e',
        },
      ),
      ChunkQuestionResult(
        chunkIndex: 1,
        questionData: {
          'text': 'valid question',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
          'explanation': 'e',
        },
      ),
    ];
  }
}

/// QuestionRepository that throws on the second create, simulating an
/// unexpected mid-batch failure after one question was already persisted
/// (#2156: the pipeline must not re-run generation over the whole document).
class ThrowingOnSecondCreateQuestionRepository extends FakeQuestionRepository {
  int attempts = 0;

  @override
  Future<Result<void>> create(Question question) async {
    attempts++;
    if (attempts == 2) {
      throw StateError('simulated mid-batch create failure');
    }
    return Result.success(null);
  }
}

/// LLM service that counts chat calls, so a test can assert no second
/// generation call happened (#2156).
class CountingLlmService extends FakeLlmService {
  int calls = 0;

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    calls++;
    return super.chat(
      message: message,
      modelId: modelId,
      systemPrompt: systemPrompt,
      localeName: localeName,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
      cacheable: cacheable,
    );
  }

}
