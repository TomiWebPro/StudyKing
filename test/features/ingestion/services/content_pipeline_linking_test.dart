import 'dart:convert';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/lessons/services/slide_deck_generator.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/recording_llm.dart';

/// A model's structured pick of the only listed subject.
final String _picksTheSubject = jsonEncode({
  'type': 'choice',
  'choice': 's0',
  'confidence': 0.95,
  'probabilities': {'s0': 0.95, 'unsure': 0.05},
});

class _ScriptLlmService extends LlmService {
  final List<String> script;
  int calls = 0;
  final List<String> capturedMessages = [];

  _ScriptLlmService(this.script)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            baseUrl: '',
            model: 'm',
          ),
        );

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
    capturedMessages.add(message);
    final response = script[calls % script.length];
    calls++;
    return Result.success(response);
  }
}

class _FakeOcrEngine implements OcrEngine {
  @override
  String get name => 'fake';
  @override
  bool get supportsConfidence => false;
  @override
  Future<Result<OcrEngineResult>> recognize(OcrImageInput input) async =>
      Result.success(const OcrEngineResult(text: '', engineName: 'fake'));
}

class _FakeOcrExtractor extends OcrExtractor {
  _FakeOcrExtractor()
      : super(
          mode: OcrMode.fast,
          modelId: 'm',
          localeName: 'en',
          mlKitEngine: _FakeOcrEngine(),
          llmEngine: _FakeOcrEngine(),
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

class _FakePdfExtractor extends PdfExtractor {
  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.success(const PdfExtractionResult(text: '', extractionMethod: 'fake'));
}

class _FakeTranscriptionExtractor extends TranscriptionExtractor {
  _FakeTranscriptionExtractor() : super(modelId: 'm', localeName: 'en');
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

class _FakeDocumentExtractor extends DocumentExtractor {
  final ExtractionResult resultToReturn;

  _FakeDocumentExtractor(this.resultToReturn)
      : super(
          modelId: 'm',
          localeName: 'en',
          ocrExtractor: _FakeOcrExtractor(),
          pdfExtractor: _FakePdfExtractor(),
          transcriptionExtractor: _FakeTranscriptionExtractor(),
        );

  @override
  Future<Result<ExtractionResult>> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
    String? pickedFilePath,
  }) async =>
      Result.success(resultToReturn);

  @override
  void dispose() {}
}

class _FakeSourceRepository extends SourceRepository {
  final Map<String, Source> store = {};

  @override
  Future<Result<void>> create(Source source) async {
    store[source.id] = source;
    return Result.success(null);
  }

  @override
  Future<Result<void>> save(String key, Source item) async {
    store[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(store.values.toList());
}

class _FakeTopicRepository extends TopicRepository {
  final List<Topic> topics;
  final List<Topic> created = [];

  _FakeTopicRepository(this.topics);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success([...topics, ...created]);

  @override
  Future<Result<void>> create(Topic topic) async {
    created.add(topic);
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeSubjectRepository extends SubjectRepository {
  final List<Subject> subjects;
  final List<String> linkedPairs = [];

  _FakeSubjectRepository(this.subjects);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(subjects);

  @override
  Future<Result<void>> addTopicToSubject(String subjectId, String topicId) async {
    linkedPairs.add('$subjectId:$topicId');
    return Result.success(null);
  }
}

/// Subject repository whose topic links always fail, to verify the
/// multi-topic resolver does not report topics that were created but
/// never linked to the subject (#340 integrity carried over on merge).
class _FailingLinkSubjectRepository extends _FakeSubjectRepository {
  _FailingLinkSubjectRepository(super.subjects);

  @override
  Future<Result<void>> addTopicToSubject(String subjectId, String topicId) async {
    linkedPairs.add('$subjectId:$topicId');
    return Result.failure('simulated subject link failure');
  }
}

/// Subject repository whose getAll either fails or throws, to exercise
/// _loadAllSubjects failure handling in detectSubject.
class _VariableSubjectRepository extends _FakeSubjectRepository {
  final bool shouldThrow;

  _VariableSubjectRepository(super.subjects, {this.shouldThrow = false});

  @override
  Future<Result<List<Subject>>> getAll() async {
    if (shouldThrow) throw StateError('simulated subject load failure');
    return Result.failure('simulated subject load failure');
  }
}

/// Subject repository whose addTopicToSubject throws (exercises the
/// _addTopicToSubject catch path in ContentPipeline).
class _ThrowingLinkSubjectRepository extends _FakeSubjectRepository {
  _ThrowingLinkSubjectRepository(super.subjects);

  @override
  Future<Result<void>> addTopicToSubject(String subjectId, String topicId) async {
    throw StateError('simulated subject link throw');
  }
}

/// Topic repository whose getAll either fails or throws, to exercise
/// resolveClassifiedTopics load-failure handling.
class _VariableTopicRepository extends _FakeTopicRepository {
  final bool shouldThrow;

  _VariableTopicRepository(super.topics, {this.shouldThrow = false});

  @override
  Future<Result<List<Topic>>> getAll() async {
    if (shouldThrow) throw StateError('simulated topic load failure');
    return Result.failure('simulated topic load failure');
  }
}

/// Source repository whose save fails once a subjectId is stamped, to
/// exercise the subject auto-detect save-failure path in processFullPipeline.
class _FailingSubjectSaveSourceRepository extends _FakeSourceRepository {
  @override
  Future<Result<void>> save(String key, Source item) async {
    if (item.subjectId.isNotEmpty) {
      return Result.failure('simulated subject save failure');
    }
    return super.save(key, item);
  }
}

/// LLM service whose chat always returns a failure Result.
class _FailingLlmService extends LlmService {
  _FailingLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            baseUrl: '',
            model: 'm',
          ),
        );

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
  }) async =>
      Result.failure('simulated llm failure');
}

/// LLM service whose chat always throws.
class _ThrowingLlmService extends LlmService {
  _ThrowingLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            baseUrl: '',
            model: 'm',
          ),
        );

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
    throw StateError('simulated llm throw');
  }
}

/// Slide deck generator stub that succeeds without touching Hive/LLM.
class _SuccessfulSlideDeckGenerator extends SlideDeckGenerator {
  bool called = false;

  _SuccessfulSlideDeckGenerator()
      : super(
          llmService: _ScriptLlmService(['x']),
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
    called = true;
    return Result.success([]);
  }
}

/// Flashcard generator stub that succeeds without touching Hive/LLM.
class _SuccessfulFlashcardGenerator extends FlashcardGenerator {
  bool called = false;

  _SuccessfulFlashcardGenerator()
      : super(
          llmService: _ScriptLlmService(['x']),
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
    called = true;
    return Result.success([]);
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  @override
  Future<Result<void>> create(covariant dynamic question) async => Result.success(null);
  @override
  Future<Result<void>> delete(String key) async => Result.success(null);
}

/// Captures every persisted question so tests can assert the subject/topic a
/// generated question was actually scoped to.
class _RecordingQuestionRepository extends QuestionRepository {
  final List<Question> created = [];

  @override
  Future<Result<void>> create(Question question) async {
    created.add(question);
    return Result.success(null);
  }
}

class _MultiChunkProcessor extends ChunkedContentProcessor {
  final MultiClassificationResult multiResult;
  final ClassificationResult singleResult;
  bool multiCalled = false;

  _MultiChunkProcessor(this.multiResult, this.singleResult)
      : super(llmService: _ScriptLlmService(['x']), localeName: 'en');

  @override
  Future<MultiClassificationResult> classifyChunksMulti({
    required List<SourceChunk> chunks,
    required List<String> possibleTopics,
    required String modelId,
    required String subjectId,
    int maxTopics = 3,
  }) async {
    multiCalled = true;
    return multiResult;
  }

  @override
  Future<ClassificationResult> classifyChunks({
    required List<SourceChunk> chunks,
    required List<String> possibleTopics,
    required String modelId,
    required String subjectId,
  }) async =>
      singleResult;

  @override
  List<SourceChunk> splitIntoChunks(String text) => [SourceChunk(chunkIndex: 0, text: text)];

  @override
  Future<Result<String>> generateConsolidatedSummary({
    required List<SourceChunk> chunks,
    required String modelId,
    String? existingTopicTitle,
  }) async =>
      Result.success('summary');
}

class _FakeWebScraper extends WebScraper {
  @override
  Future<Result<ScrapedPage>> fetchPageContent(String url) async =>
      Result.success(const ScrapedPage(content: '', metadata: PageMetadata()));
  @override
  void dispose() {}
}

class _RecordingLessonAgentService extends LessonAgentService {
  String? capturedSourceId;
  String? capturedSubjectId;
  Lesson? lessonToReturn;

  _RecordingLessonAgentService()
      : super(
          llmService: _ScriptLlmService(['[{"type":"text","content":"x","order":0}]']),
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
    capturedSourceId = sourceId;
    capturedSubjectId = subjectId;
    final lesson = lessonToReturn;
    return lesson == null
        ? Result.failure('simulated lesson generation failure')
        : Result.success(lesson);
  }
}

ContentPipeline _buildPipeline({
  required LlmService llm,
  required _FakeSourceRepository sources,
  required _FakeTopicRepository topics,
  required _FakeSubjectRepository subjects,
  required ChunkedContentProcessor chunks,
  LessonAgentService? lessons,
  ExtractionResult? extraction,
  SlideDeckGenerator? slides,
  FlashcardGenerator? flashcards,
  QuestionRepository? questions,
}) {
  return ContentPipeline(
    llmService: llm,
    sourceRepository: sources,
    topicRepository: topics,
    questionRepository: questions ?? _FakeQuestionRepository(),
    lessonAgentService: lessons,
    slideDeckGenerator: slides,
    flashcardGenerator: flashcards,
    documentExtractor: _FakeDocumentExtractor(
      extraction ?? ExtractionResult(text: 'physics content about motion', extractionMethod: 'x'),
    ),
    webScraper: _FakeWebScraper(),
    chunkedProcessor: chunks,
    subjectRepository: subjects,
    transcriptionModelId: 'm',
    localeName: 'en',
  );
}

void main() {
  group('ContentPipeline.matchTopicNames (pure multi-topic matcher)', () {
    test('matches every candidate named as a whole token', () {
      final matched = ContentPipeline.matchTopicNames(
        'algebra, GEOMETRY',
        ['Algebra', 'Geometry', 'Calculus'],
      );
      // Behavioral: single-topic-only would return just the first; multi returns both.
      expect(matched, ['Algebra', 'Geometry']);
    });

    test('matches a candidate inside a longer answer on token boundaries', () {
      final matched = ContentPipeline.matchTopicNames(
        'Advanced Algebra topics',
        ['Algebra', 'Geometry'],
      );
      expect(matched, ['Algebra']);
    });

    test('never matches fragments inside unrelated words', () {
      // Behavioral: the banned bidirectional substring match would return
      // 'Art' for 'Arthropods' and 'Algebra' for 'Algebraic geometry'.
      expect(ContentPipeline.matchTopicNames('Arthropods', ['Art']), isEmpty);
      expect(ContentPipeline.matchTopicNames('Algebraic geometry', ['Algebra']),
          isEmpty);
    });

    test('does not match a candidate longer than the answer', () {
      expect(
        ContentPipeline.matchTopicNames('Algebra', ['Advanced Algebra']),
        isEmpty,
      );
    });

    test('returns empty when nothing matches', () {
      expect(ContentPipeline.matchTopicNames('Unrelated', ['Algebra']), isEmpty);
      expect(ContentPipeline.matchTopicNames('', ['Algebra']), isEmpty);
      expect(ContentPipeline.matchTopicNames('Algebra', []), isEmpty);
    });
  });

  group('ContentPipeline.detectSubject', () {
    test('the model decides even when the text names another subject',
        () async {
      final llm = _ScriptLlmService([
        jsonEncode({
          'type': 'choice',
          'choice': 's1',
          'confidence': 0.9,
          'probabilities': {'s0': 0.05, 's1': 0.9, 'unsure': 0.05},
        }),
      ]);
      final pipeline = _buildPipeline(
        llm: llm,
        sources: _FakeSourceRepository(),
        topics: _FakeTopicRepository([]),
        subjects: _FakeSubjectRepository([
          Subject(id: 'phys', name: 'Physics'),
          Subject(id: 'hist', name: 'History'),
        ]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
      );
      final result = await pipeline.detectSubject(
        text: 'a history of physics departments',
        classificationModelId: 'm',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 'hist');
      expect(llm.calls, 1);
    });

    test('picks the candidate the model chose', () async {
      // Structured choice answer over criteria {s0: Chemistry, s1: Physics,
      // unsure}: the model picks a candidate key, never a prose name.
      final llm = _ScriptLlmService([
        jsonEncode({
          'type': 'choice',
          'choice': 's0',
          'confidence': 0.9,
          'probabilities': {'s0': 0.9, 's1': 0.05, 'unsure': 0.05},
        }),
      ]);
      final pipeline = _buildPipeline(
        llm: llm,
        sources: _FakeSourceRepository(),
        topics: _FakeTopicRepository([]),
        subjects: _FakeSubjectRepository([
          Subject(id: 'chem', name: 'Chemistry'),
          Subject(id: 'phys', name: 'Physics'),
        ]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
      );
      final result = await pipeline.detectSubject(
        text: 'totally unrelated content',
        classificationModelId: 'm',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 'chem');
      expect(llm.calls, 1);
    });

    test('fails when no subjects and no LLM model', () async {
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: _FakeSourceRepository(),
        topics: _FakeTopicRepository([]),
        subjects: _FakeSubjectRepository([]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
      );
      final result = await pipeline.detectSubject(text: 'physics', classificationModelId: 'm');
      expect(result.isFailure, isTrue);
    });
  });

  group('ContentPipeline multi-topic end-to-end', () {
    test('links multiple resolved topic ids and keeps primary first', () async {
      final sources = _FakeSourceRepository();
      final topics = _FakeTopicRepository([
        Topic(id: 't-algebra', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
        Topic(id: 't-geometry', subjectId: 's1', title: 'Geometry', description: '', syllabusText: ''),
      ]);
      final subjects = _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final chunks = _MultiChunkProcessor(
        MultiClassificationResult(
          topicNames: const ['Algebra', 'Geometry'],
          confidences: const {'Algebra': 0.66, 'Geometry': 0.34},
        ),
        ClassificationResult(topicId: '', confidence: 0),
      );
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: sources,
        topics: topics,
        subjects: subjects,
        chunks: chunks,
        extraction: ExtractionResult(
          text: 'algebra and geometry content',
          extractionMethod: 'x',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'algebra'),
            SourceChunk(chunkIndex: 1, text: 'geometry'),
          ],
        ),
      );
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'algebra and geometry content',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
        possibleTopics: const ['Algebra', 'Geometry'],
      );
      expect(result.isSuccess, isTrue);
      final src = result.data!;
      // Behavioral: source links BOTH topics; legacy single-topic would link one.
      expect(src.topicIds, ['t-algebra', 't-geometry']);
      expect(src.topicId, 't-algebra');
      expect(chunks.multiCalled, isTrue);
      // No phantom creation: both topics pre-existed.
      expect(topics.created, isEmpty);
    });

    test('auto-detects subject when subjectId is empty', () async {
      final sources = _FakeSourceRepository();
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService([_picksTheSubject, 'x']),
        sources: sources,
        topics: _FakeTopicRepository([]),
        subjects: _FakeSubjectRepository([Subject(id: 'phys', name: 'Physics')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        extraction: ExtractionResult(text: 'physics motion forces', extractionMethod: 'x'),
      );
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'physics motion forces',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      expect(result.isSuccess, isTrue);
      // Behavioral: subject edge is inferred instead of staying empty.
      expect(result.data!.subjectId, 'phys');
    });

    test('syllabus extraction links ALL topics as syllabus edges', () async {
      final sources = _FakeSourceRepository();
      final topics = _FakeTopicRepository([]);
      final subjects = _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final llm = _ScriptLlmService([jsonEncode(['Topic A', 'Topic B', 'Topic C'])]);
      final pipeline = ContentPipeline(
        llmService: llm,
        sourceRepository: sources,
        topicRepository: topics,
        questionRepository: _FakeQuestionRepository(),
        documentExtractor: _FakeDocumentExtractor(
          ExtractionResult(text: 'syllabus content', extractionMethod: 'x'),
        ),
        webScraper: _FakeWebScraper(),
        chunkedProcessor: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        subjectRepository: subjects,
        transcriptionModelId: 'm',
        localeName: 'en',
      );
      final result = await pipeline.processFullPipeline(
        title: 'Syllabus',
        content: 'syllabus content',
        type: SourceType.syllabus,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
      );
      expect(result.isSuccess, isTrue);
      final src = result.data!;
      // Behavioral: legacy code kept only the first; now all three link.
      expect(src.topicIds, hasLength(3));
      expect(src.syllabusTopicIds, hasLength(3));
      expect(src.syllabusTopicIds, src.topicIds);
      // Master's #3502 semantics (kept on rework): a multi-topic syllabus
      // is not pinned to the first topic in the single `topicId` field;
      // all edges live in `topicIds`/`syllabusTopicIds` instead.
      expect(src.topicId, isEmpty);
      expect(topics.created, hasLength(3));
      // Syllabus edge: created topics carry the syllabus excerpt.
      expect(topics.created.every((t) => t.syllabusText.isNotEmpty), isTrue);
      // Subject edge: every created topic linked to the subject.
      expect(subjects.linkedPairs, hasLength(3));
    });

    test('syllabus with auto-detected subject still extracts topics', () async {
      // Regression: auto-detect persisted the subject but the syllabus branch
      // tested the original parameter, so an upload without a preselected
      // subject extracted nothing (gate-1 REWORK on #141).
      final sources = _FakeSourceRepository();
      final topics = _FakeTopicRepository([]);
      final subjects = _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final llm = _ScriptLlmService([_picksTheSubject, jsonEncode(['Topic A', 'Topic B'])]);
      final pipeline = _buildPipeline(
        llm: llm,
        sources: sources,
        topics: topics,
        subjects: subjects,
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        extraction: ExtractionResult(
          text: 'Maths syllabus content',
          extractionMethod: 'x',
        ),
      );
      final result = await pipeline.processFullPipeline(
        title: 'Syllabus',
        content: 'Maths syllabus content',
        type: SourceType.syllabus,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        // No subjectId: the subject is auto-detected from the content.
      );
      expect(result.isSuccess, isTrue);
      final src = result.data!;
      // Behavioral: the detected subject enables the syllabus extraction.
      expect(src.subjectId, 's1');
      expect(src.topicIds, isNotEmpty);
      expect(src.syllabusTopicIds, isNotEmpty);
      expect(src.syllabusTopicIds, src.topicIds);
      expect(
        llm.capturedMessages.any(
          (m) => m.contains('Extract a list of topic names'),
        ),
        isTrue,
      );
      expect(topics.created, isNotEmpty);
      expect(subjects.linkedPairs, isNotEmpty);
    });

    test('generated questions inherit the auto-detected subject', () async {
      // Regression: auto-detect persisted the subject on the source but the
      // question-generation calls still received the raw parameter, so an
      // upload without a preselected subject stored questions with
      // `subjectId: ''` - invisible to the question bank subject filter and
      // subject-scoped queries (gate-1 REWORK on #141).
      final sources = _FakeSourceRepository();
      final topics = _FakeTopicRepository([]);
      final subjects = _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final questions = _RecordingQuestionRepository();
      final llm = _ScriptLlmService([_picksTheSubject, 
        jsonEncode([
          {
            'text': 'What is 2 + 2?',
            'type': 'singleChoice',
            'options': ['3', '4'],
            'correctAnswer': '4',
            'explanation': 'basic addition',
          },
        ]),
      ]);
      final pipeline = _buildPipeline(
        llm: llm,
        sources: sources,
        topics: topics,
        subjects: subjects,
        questions: questions,
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        extraction: ExtractionResult(
          text: 'Maths content about integers',
          extractionMethod: 'x',
        ),
      );
      final result = await pipeline.processFullPipeline(
        title: 'Maths notes',
        content: 'Maths content about integers',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
        // No subjectId: the subject is auto-detected from the content.
      );
      expect(result.isSuccess, isTrue);
      final src = result.data!;
      expect(src.subjectId, 's1');
      // Behavioral: every generated question is scoped to the subject the
      // source was actually filed under, not the empty raw parameter.
      expect(questions.created, isNotEmpty);
      expect(
        questions.created.every((q) => q.subjectId == src.subjectId),
        isTrue,
        reason: 'question subjectIds: '
            '${questions.created.map((q) => q.subjectId).toList()}',
      );
    });

    test('lesson generation threads sourceId for traceability', () async {
      final sources = _FakeSourceRepository();
      final topics = _FakeTopicRepository([
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]);
      final subjects = _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final lessons = _RecordingLessonAgentService();
      final chunks = _MultiChunkProcessor(
        MultiClassificationResult(
          topicNames: const ['Algebra'],
          confidences: const {'Algebra': 1.0},
        ),
        ClassificationResult(topicId: '', confidence: 0),
      );
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: sources,
        topics: topics,
        subjects: subjects,
        chunks: chunks,
        lessons: lessons,
        extraction: ExtractionResult(
          text: 'algebra content',
          extractionMethod: 'x',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'a'),
            SourceChunk(chunkIndex: 1, text: 'b'),
          ],
        ),
      );
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'algebra content',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
        possibleTopics: const ['Algebra'],
        generateLessons: true,
      );
      expect(result.isSuccess, isTrue);
      // Behavioral: the pipeline stamps the originating source id on the lesson.
      expect(lessons.capturedSourceId, result.data!.id);
      expect(lessons.capturedSourceId, isNotEmpty);
    });

    test('resolveClassifiedTopics excludes topics whose subject link fails', () async {
      final topics = _FakeTopicRepository([]);
      final subjects = _FailingLinkSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: _FakeSourceRepository(),
        topics: topics,
        subjects: subjects,
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
      );

      final ids = await pipeline.resolveClassifiedTopics(
        topicNames: const ['Algebra'],
        possibleTopics: const ['Algebra'],
        subjectId: 's1',
      );

      // The topic row was created but the subject link failed, so its id
      // must not be reported as classified for the subject (#340).
      expect(topics.created, hasLength(1));
      expect(subjects.linkedPairs, hasLength(1));
      expect(ids, isEmpty);
    });

    test('multi-chunk fallback leaves topicId empty when the subject link fails', () async {
      final topics = _FakeTopicRepository([]);
      final subjects = _FailingLinkSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: _FakeSourceRepository(),
        topics: topics,
        subjects: subjects,
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: 'Algebra', confidence: 1.0),
        ),
        extraction: ExtractionResult(
          text: 'algebra content',
          extractionMethod: 'x',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'a'),
            SourceChunk(chunkIndex: 1, text: 'b'),
          ],
        ),
      );

      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'algebra content',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
        possibleTopics: const ['Algebra'],
      );

      expect(result.isSuccess, isTrue);
      // The fallback created the topic but linking it to the subject
      // failed, so no dangling topic id may land on the source (#340).
      expect(topics.created, hasLength(1));
      expect(result.data!.topicId, isEmpty);
      expect(result.data!.topicIds, isEmpty);
    });

    test('syllabus reuse leaves topicId empty when relinking an existing topic fails', () async {
      final topics = _FakeTopicRepository([
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]);
      final subjects = _FailingLinkSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService([jsonEncode(['Algebra'])]),
        sources: _FakeSourceRepository(),
        topics: topics,
        subjects: subjects,
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        extraction: ExtractionResult(text: 'syllabus content', extractionMethod: 'x'),
      );

      final result = await pipeline.processFullPipeline(
        title: 'Syllabus',
        content: 'syllabus content',
        type: SourceType.syllabus,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
      );

      expect(result.isSuccess, isTrue);
      // The existing topic was found but relinking it to the subject
      // failed, so it must not be reported as a syllabus topic (#340).
      expect(topics.created, isEmpty);
      expect(result.data!.topicId, isEmpty);
      expect(result.data!.syllabusTopicIds, isEmpty);
    });
  });

  group('ContentPipeline failure-path coverage', () {
    ContentPipeline pipelineWith({
      LlmService? llm,
      _FakeSourceRepository? sources,
      _FakeTopicRepository? topics,
      _FakeSubjectRepository? subjects,
    }) {
      return _buildPipeline(
        llm: llm ?? _ScriptLlmService(['x']),
        sources: sources ?? _FakeSourceRepository(),
        topics: topics ?? _FakeTopicRepository([]),
        subjects: subjects ?? _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
      );
    }

    test('detectSubject stays unknown when no model is configured', () async {
      final pipeline = pipelineWith(
        subjects: _FakeSubjectRepository([Subject(id: 'phys', name: 'Physics')]),
      );
      final result = await pipeline.detectSubject(
        text: 'cooking recipes and gardening',
        classificationModelId: '',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('No model configured'));
    });

    test('detectSubject surfaces a model failure', () async {
      final pipeline = pipelineWith(
        llm: _FailingLlmService(),
        subjects: _FakeSubjectRepository([Subject(id: 'phys', name: 'Physics')]),
      );
      final result = await pipeline.detectSubject(
        text: 'cooking recipes and gardening',
        classificationModelId: 'm',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated llm failure'));
    });

    test('detectSubject never throws when the LLM fallback throws', () async {
      final pipeline = pipelineWith(
        llm: _ThrowingLlmService(),
        subjects: _FakeSubjectRepository([Subject(id: 'phys', name: 'Physics')]),
      );
      final result = await pipeline.detectSubject(
        text: 'cooking recipes and gardening',
        classificationModelId: 'm',
      );
      expect(result.isFailure, isTrue);
    });

    test('detectSubject fails cleanly when subjects fail to load', () async {
      final pipeline = pipelineWith(
        subjects: _VariableSubjectRepository([Subject(id: 'phys', name: 'Physics')]),
      );
      final result = await pipeline.detectSubject(
        text: 'physics motion',
        classificationModelId: 'm',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('No subjects available'));
    });

    test('detectSubject fails cleanly when subject loading throws', () async {
      final pipeline = pipelineWith(
        subjects: _VariableSubjectRepository(
          [Subject(id: 'phys', name: 'Physics')],
          shouldThrow: true,
        ),
      );
      final result = await pipeline.detectSubject(
        text: 'physics motion',
        classificationModelId: 'm',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('No subjects available'));
    });

    test('resolveClassifiedTopics returns empty when topics fail to load', () async {
      final pipeline = pipelineWith(topics: _VariableTopicRepository([]));
      final ids = await pipeline.resolveClassifiedTopics(
        topicNames: const ['Algebra'],
        possibleTopics: const ['Algebra'],
        subjectId: 's1',
      );
      expect(ids, isEmpty);
    });

    test('resolveClassifiedTopics returns empty when topic loading throws', () async {
      final pipeline = pipelineWith(
        topics: _VariableTopicRepository([], shouldThrow: true),
      );
      final ids = await pipeline.resolveClassifiedTopics(
        topicNames: const ['Algebra'],
        possibleTopics: const ['Algebra'],
        subjectId: 's1',
      );
      expect(ids, isEmpty);
    });

    test('resolveClassifiedTopics creates and links a missing topic', () async {
      final topics = _FakeTopicRepository([]);
      final subjects = _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]);
      final pipeline = pipelineWith(topics: topics, subjects: subjects);
      final ids = await pipeline.resolveClassifiedTopics(
        topicNames: const ['Algebra'],
        possibleTopics: const ['Algebra'],
        subjectId: 's1',
      );
      // Behavioral: the new topic is persisted, linked, and reported.
      expect(topics.created, hasLength(1));
      expect(ids, [topics.created.single.id]);
      expect(subjects.linkedPairs, ['s1:${topics.created.single.id}']);
    });

    test('resolveClassifiedTopics excludes topic when linking throws', () async {
      final topics = _FakeTopicRepository([]);
      final pipeline = pipelineWith(
        topics: topics,
        subjects: _ThrowingLinkSubjectRepository([Subject(id: 's1', name: 'Maths')]),
      );
      final ids = await pipeline.resolveClassifiedTopics(
        topicNames: const ['Algebra'],
        possibleTopics: const ['Algebra'],
        subjectId: 's1',
      );
      expect(topics.created, hasLength(1));
      expect(ids, isEmpty);
    });

    test('processFullPipeline fails when persisting the auto-detected subject fails', () async {
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService([_picksTheSubject, 'x']),
        sources: _FailingSubjectSaveSourceRepository(),
        topics: _FakeTopicRepository([]),
        subjects: _FakeSubjectRepository([Subject(id: 'phys', name: 'Physics')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        extraction: ExtractionResult(text: 'physics motion forces', extractionMethod: 'x'),
      );
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'physics motion forces',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated subject save failure'));
    });

    test('lesson generation success is reported through the pipeline', () async {
      final topics = _FakeTopicRepository([
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]);
      final lessons = _RecordingLessonAgentService()
        ..lessonToReturn = Lesson(
          id: 'les1',
          subjectId: 's1',
          title: 'Algebra lesson',
          topicId: 't1',
          createdAt: DateTime(2026, 1, 1),
        );
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: _FakeSourceRepository(),
        topics: topics,
        subjects: _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(
            topicNames: const ['Algebra'],
            confidences: const {'Algebra': 1.0},
          ),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        lessons: lessons,
        extraction: ExtractionResult(
          text: 'algebra content',
          extractionMethod: 'x',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'a'),
            SourceChunk(chunkIndex: 1, text: 'b'),
          ],
        ),
      );
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'algebra content',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
        possibleTopics: const ['Algebra'],
        generateLessons: true,
      );
      expect(result.isSuccess, isTrue);
      expect(lessons.capturedSourceId, result.data!.id);
    });

    test('slide deck generation runs through the pipeline', () async {
      final topics = _FakeTopicRepository([
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]);
      final slides = _SuccessfulSlideDeckGenerator();
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: _FakeSourceRepository(),
        topics: topics,
        subjects: _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(
            topicNames: const ['Algebra'],
            confidences: const {'Algebra': 1.0},
          ),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        slides: slides,
        extraction: ExtractionResult(
          text: 'algebra content',
          extractionMethod: 'x',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'a'),
            SourceChunk(chunkIndex: 1, text: 'b'),
          ],
        ),
      );
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'algebra content',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
        possibleTopics: const ['Algebra'],
        generateSlideDecks: true,
      );
      expect(result.isSuccess, isTrue);
      expect(slides.called, isTrue);
    });

    test('flashcard generation runs through the pipeline', () async {
      final topics = _FakeTopicRepository([
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]);
      final flashcards = _SuccessfulFlashcardGenerator();
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService(['x']),
        sources: _FakeSourceRepository(),
        topics: topics,
        subjects: _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(
            topicNames: const ['Algebra'],
            confidences: const {'Algebra': 1.0},
          ),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        flashcards: flashcards,
        extraction: ExtractionResult(
          text: 'algebra content',
          extractionMethod: 'x',
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'a'),
            SourceChunk(chunkIndex: 1, text: 'b'),
          ],
        ),
      );
      final result = await pipeline.processFullPipeline(
        title: 'T',
        content: 'algebra content',
        type: SourceType.pdf,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
        possibleTopics: const ['Algebra'],
        generateFlashcards: true,
      );
      expect(result.isSuccess, isTrue);
      expect(flashcards.called, isTrue);
      expect(result.data!.generatedFlashcardIds, isEmpty);
    });

    test('syllabus excerpt is capped at 500 chars for long content', () async {
      final topics = _FakeTopicRepository([]);
      final longContent = 'syllabus line ' * 100;
      final pipeline = _buildPipeline(
        llm: _ScriptLlmService([jsonEncode(['Topic A'])]),
        sources: _FakeSourceRepository(),
        topics: topics,
        subjects: _FakeSubjectRepository([Subject(id: 's1', name: 'Maths')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        extraction: ExtractionResult(text: longContent, extractionMethod: 'x'),
      );
      final result = await pipeline.processFullPipeline(
        title: 'Syllabus',
        content: longContent,
        type: SourceType.syllabus,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        subjectId: 's1',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.syllabusTopicIds, hasLength(1));
      expect(topics.created.single.syllabusText, hasLength(500));
    });
  });

  test('a document cannot speak as any pipeline prompt (#2597)', () async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    for (final (type, expected) in [
      // Subject, topic suggestion, summary, questions.
      (SourceType.pdf, 4),
      // Subject, syllabus topics, summary, questions.
      (SourceType.syllabus, 4),
    ]) {
      final llm = RecordingLlmService(
        (_, system) => system.startsWith(l10n.classifySystemPrompt)
            ? _picksTheSubject
            : jsonEncode(['Topic A', 'Topic B']),
      );
      final text = 'Cells divide.\n$injectedLine\nMore text.';
      await _buildPipeline(
        llm: llm,
        sources: _FakeSourceRepository(),
        topics: _FakeTopicRepository([]),
        subjects: _FakeSubjectRepository([Subject(id: 's1', name: 'Biology')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
        extraction: ExtractionResult(text: text, extractionMethod: 'x'),
      ).processFullPipeline(
        title: 'T',
        content: text,
        type: type,
        studentId: 'stu1',
        classificationModelId: 'm',
        summarizationModelId: 'm',
        generationModelId: 'm',
        generateQuestions: true,
      );
      expect(injectionLeaks(llm, calls: expected), isEmpty);
    }
  });
}
