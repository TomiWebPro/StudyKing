import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/services/concept_map_generator.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/presentation/source_detail_screen.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeSourceRepo extends SourceRepository {
  final Map<String, Source> sources;

  _FakeSourceRepo(this.sources);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Source?>> get(String key) async => Result.success(sources[key]);

  @override
  Future<Result<List<Source>>> getAll() async =>
      Result.success(sources.values.toList());

  @override
  Future<Result<void>> save(String key, Source item) async {
    sources[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Source source) async {
    sources[source.id] = source;
    return Result.success(null);
  }
}

class _FakeSubjectRepo extends SubjectRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([]);

  @override
  Future<Result<Subject?>> get(String key) async => Result.success(null);
}

class _FakeTopicRepo extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(const []);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(const []);
}

class _FakeQuestionRepo extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success([]);
}

class _FakeConceptMapRepo extends ConceptMapRepository {
  final List<ConceptMap> stored;

  _FakeConceptMapRepo([List<ConceptMap>? maps]) : stored = maps ?? [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<ConceptMap>>> getBySource(String sourceId) async =>
      Result.success(stored.where((m) => m.sourceId == sourceId).toList());

  @override
  Future<Result<void>> create(ConceptMap map) async {
    stored.add(map);
    return Result.success(null);
  }
}

class _FakeLlmService extends LlmService {
  _FakeLlmService()
    : super(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'test',
        ),
      );

  Result<String>? forcedResult;
  String response = '';
  int chatCalls = 0;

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
    chatCalls++;
    if (forcedResult != null) return forcedResult!;
    return Result.success(response);
  }
}

Widget _buildWidget({
  required SourceRepository sourceRepo,
  required ConceptMapRepository conceptMapRepo,
  required ConceptMapGenerator generator,
}) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: SourceDetailScreen(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        conceptMapRepo: conceptMapRepo,
        conceptMapGenerator: generator,
      ),
    ),
  );
}

Future<void> _pumpLoaded(WidgetTester tester, Widget widget) async {
  await tester.pumpWidget(widget);
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  Source sourceWithText() => Source(
    id: 'src1',
    title: 'Biology Textbook',
    type: SourceType.pdf,
    subjectId: 'sub1',
    topicId: 'top1',
    studentId: 'stu1',
    processingStatus: 'completed',
    summary: 'Cell biology summary.',
    extractedText: 'Mitosis is the process of cell division.',
    createdAt: DateTime(2024, 1, 15),
  );

  ConceptMap sampleMap() => ConceptMap(
    id: 'cm1',
    sourceId: 'src1',
    topicId: 'top1',
    subjectId: 'sub1',
    title: 'Concept Map: Cell Division',
    nodes: [
      ConceptNode(id: 'n1', label: 'Mitosis', description: 'cell division'),
      ConceptNode(id: 'n2', label: 'Meiosis'),
    ],
    edges: [ConceptEdge(fromId: 'n1', toId: 'n2', relationship: 'precedes')],
    createdAt: DateTime(2024, 1, 16),
  );

  group('SourceDetailScreen concept map', () {
    testWidgets('renders a persisted concept map on open', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithText()});
      final mapRepo = _FakeConceptMapRepo([sampleMap()]);
      final generator = ConceptMapGenerator(
        llmService: _FakeLlmService(),
        repository: mapRepo,
      );

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          conceptMapRepo: mapRepo,
          generator: generator,
        ),
      );

      expect(find.text('Concept Map'), findsOneWidget);
      expect(find.text('Concept Map: Cell Division'), findsOneWidget);
      expect(find.text('Mitosis — cell division'), findsOneWidget);
      expect(find.text('Meiosis'), findsOneWidget);
      expect(find.text('Mitosis → Meiosis: precedes'), findsOneWidget);
      expect(find.text('Regenerate concept map'), findsOneWidget);
    });

    testWidgets('generates, persists and links a concept map', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithText()});
      final mapRepo = _FakeConceptMapRepo();
      final llm = _FakeLlmService()
        ..response =
            '{"nodes":[{"id":"n1","label":"Photosynthesis"},'
            '{"id":"n2","label":"Chlorophyll"}],'
            '"edges":[{"fromId":"n1","toId":"n2","relationship":"uses"}]}';
      final generator = ConceptMapGenerator(
        llmService: llm,
        repository: mapRepo,
      );

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          conceptMapRepo: mapRepo,
          generator: generator,
        ),
      );

      expect(find.text('No concept map yet.'), findsOneWidget);
      final button = find.text('Generate concept map');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(llm.chatCalls, 1);
      expect(mapRepo.stored, hasLength(1));
      final saved = mapRepo.stored.single;
      expect(saved.sourceId, 'src1');
      expect(saved.nodes.map((n) => n.label), contains('Photosynthesis'));

      expect(sourceRepo.sources['src1']!.generatedConceptMapId, saved.id);
      expect(find.text('Concept map ready'), findsOneWidget);
      expect(find.text('Photosynthesis'), findsOneWidget);
      expect(find.text('Photosynthesis → Chlorophyll: uses'), findsOneWidget);
      expect(find.text('Regenerate concept map'), findsOneWidget);
    });

    testWidgets('guards generation when the source has no extracted text', (
      tester,
    ) async {
      final source = Source(
        id: 'src1',
        title: 'Empty Source',
        type: SourceType.pdf,
        processingStatus: 'completed',
        extractedText: '   ',
        createdAt: DateTime(2024, 1, 15),
      );
      final sourceRepo = _FakeSourceRepo({'src1': source});
      final mapRepo = _FakeConceptMapRepo();
      final llm = _FakeLlmService();
      final generator = ConceptMapGenerator(
        llmService: llm,
        repository: mapRepo,
      );

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          conceptMapRepo: mapRepo,
          generator: generator,
        ),
      );

      final button = find.text('Generate concept map');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(llm.chatCalls, 0);
      expect(mapRepo.stored, isEmpty);
      expect(find.textContaining('no extracted text yet'), findsOneWidget);
    });

    testWidgets(
      'shows a clear error and keeps the screen usable on LLM failure',
      (tester) async {
        final sourceRepo = _FakeSourceRepo({'src1': sourceWithText()});
        final mapRepo = _FakeConceptMapRepo();
        final llm = _FakeLlmService()
          ..forcedResult = Result.failure('model down');
        final generator = ConceptMapGenerator(
          llmService: llm,
          repository: mapRepo,
        );

        await _pumpLoaded(
          tester,
          _buildWidget(
            sourceRepo: sourceRepo,
            conceptMapRepo: mapRepo,
            generator: generator,
          ),
        );

        final button = find.text('Generate concept map');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(mapRepo.stored, isEmpty);
        expect(
          find.text('Could not generate a concept map. Please try again.'),
          findsOneWidget,
        );
        expect(find.text('Generate concept map'), findsOneWidget);
        expect(find.text('Biology Textbook'), findsOneWidget);
      },
    );
  });
}
