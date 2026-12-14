import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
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
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';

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
  Future<ExtractionResult> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
  }) async =>
      resultToReturn;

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
  Future<void> init() async {}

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

class _FakeQuestionRepository extends QuestionRepository {
  @override
  Future<Result<void>> create(covariant dynamic question) async => Result.success(null);
  @override
  Future<Result<void>> delete(String key) async => Result.success(null);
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
  Future<Lesson?> generateLessonFromSource({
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
    return null;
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
}) {
  return ContentPipeline(
    llmService: llm,
    sourceRepository: sources,
    topicRepository: topics,
    questionRepository: _FakeQuestionRepository(),
    lessonAgentService: lessons,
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
    test('returns all matches for a JSON array response', () {
      final matched = ContentPipeline.matchTopicNames(
        '["Algebra", "Geometry"]',
        ['Algebra', 'Geometry', 'Calculus'],
      );
      // Behavioral: single-topic-only would return just the first; multi returns both.
      expect(matched, ['Algebra', 'Geometry']);
    });

    test('matches comma list with normalized casing', () {
      final matched = ContentPipeline.matchTopicNames(
        'algebra, GEOMETRY',
        ['Algebra', 'Geometry'],
      );
      expect(matched, ['Algebra', 'Geometry']);
    });

    test('matches substring either direction and dedupes', () {
      final matched = ContentPipeline.matchTopicNames(
        'Advanced Algebra topics',
        ['Algebra', 'Geometry'],
      );
      expect(matched, ['Algebra']);
    });

    test('returns empty when nothing matches', () {
      expect(ContentPipeline.matchTopicNames('Unrelated', ['Algebra']), isEmpty);
      expect(ContentPipeline.matchTopicNames('', ['Algebra']), isEmpty);
      expect(ContentPipeline.matchTopicNames('Algebra', []), isEmpty);
    });
  });

  group('ContentPipeline.matchSubjectId (pure subject matcher)', () {
    test('matches subject name in content', () {
      final subjects = [
        Subject(id: 'phys', name: 'Physics'),
        Subject(id: 'chem', name: 'Chemistry'),
      ];
      expect(ContentPipeline.matchSubjectId('intro to physics motion', subjects), 'phys');
    });

    test('matches subject code in content', () {
      final subjects = [
        Subject(id: 'phys', name: 'Physics', code: 'PHY101'),
      ];
      expect(ContentPipeline.matchSubjectId('phy101 lab notes', subjects), 'phys');
    });

    test('returns empty when no match', () {
      expect(ContentPipeline.matchSubjectId('cooking recipes', [Subject(id: 'p', name: 'Physics')]),
          isEmpty);
    });
  });

  group('ContentPipeline.detectSubject', () {
    test('resolves via keyword without calling LLM', () async {
      final llm = _ScriptLlmService(['should-not-be-used']);
      final pipeline = _buildPipeline(
        llm: llm,
        sources: _FakeSourceRepository(),
        topics: _FakeTopicRepository([]),
        subjects: _FakeSubjectRepository([Subject(id: 'phys', name: 'Physics')]),
        chunks: _MultiChunkProcessor(
          MultiClassificationResult(topicNames: const [], confidences: const {}),
          ClassificationResult(topicId: '', confidence: 0),
        ),
      );
      final result = await pipeline.detectSubject(
        text: 'physics motion and forces',
        classificationModelId: 'm',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 'phys');
      // Behavioral: keyword hit avoids the LLM fallback entirely.
      expect(llm.calls, 0);
    });

    test('falls back to LLM when keyword misses', () async {
      final llm = _ScriptLlmService(['Chemistry']);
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
        llm: _ScriptLlmService(['x']),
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
      expect(src.topicId, src.topicIds.first);
      expect(topics.created, hasLength(3));
      // Syllabus edge: created topics carry the syllabus excerpt.
      expect(topics.created.every((t) => t.syllabusText.isNotEmpty), isTrue);
      // Subject edge: every created topic linked to the subject.
      expect(subjects.linkedPairs, hasLength(3));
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
}
