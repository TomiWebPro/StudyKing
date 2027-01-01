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
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/flashcards/services/study_guide_generator.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/presentation/source_detail_screen.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeSourceRepo extends SourceRepository {
  final Map<String, Source> sources;
  bool failOnSave = false;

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
    if (failOnSave) return Result.failure('Hive write failed');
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

class _FakeStudyGuideRepo extends StudyGuideRepository {
  final List<StudyGuide> stored;

  _FakeStudyGuideRepo([List<StudyGuide>? guides]) : stored = guides ?? [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudyGuide>>> getBySource(String sourceId) async =>
      Result.success(stored.where((g) => g.sourceId == sourceId).toList());

  @override
  Future<Result<void>> create(StudyGuide guide) async {
    stored.add(guide);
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
  /// Runs while the LLM call is in flight, so a test can simulate a
  /// concurrent write to the source (topic edit, reprocess) mid-generation.
  void Function()? onChat;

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
    onChat?.call();
    if (forcedResult != null) return forcedResult!;
    return Result.success(response);
  }
}

Widget _buildWidget({
  required SourceRepository sourceRepo,
  required StudyGuideRepository studyGuideRepo,
  required StudyGuideGenerator generator,
  TopicRepository? topicRepo,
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
        topicRepo: topicRepo ?? _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        studyGuideRepo: studyGuideRepo,
        studyGuideGenerator: generator,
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

  group('SourceDetailScreen study guide', () {
    testWidgets('renders a persisted study guide on open', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithText()});
      final guide = StudyGuide(
        id: 'sg1',
        sourceId: 'src1',
        topicId: 'top1',
        subjectId: 'sub1',
        title: 'Study Guide: Biology',
        content: 'Key concepts: mitosis, meiosis.',
        createdAt: DateTime(2024, 1, 16),
      );
      final guideRepo = _FakeStudyGuideRepo([guide]);
      final generator =
          StudyGuideGenerator(llmService: _FakeLlmService(), repository: guideRepo);

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          studyGuideRepo: guideRepo,
          generator: generator,
        ),
      );

      expect(find.text('Study Guide'), findsOneWidget);
      expect(find.text('Study Guide: Biology'), findsOneWidget);
      expect(find.textContaining('Key concepts: mitosis'), findsOneWidget);
      expect(find.text('Regenerate study guide'), findsOneWidget);
    });

    testWidgets('generates, persists and links a study guide', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithText()});
      final guideRepo = _FakeStudyGuideRepo();
      final llm = _FakeLlmService()
        ..response = '# Key Concepts\n- Mitosis\n- Meiosis';
      final generator =
          StudyGuideGenerator(llmService: llm, repository: guideRepo);

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          studyGuideRepo: guideRepo,
          generator: generator,
        ),
      );

      expect(find.text('No study guide yet.'), findsOneWidget);
      final button = find.text('Generate study guide');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(llm.chatCalls, 1);
      expect(guideRepo.stored, hasLength(1));
      final saved = guideRepo.stored.single;
      expect(saved.sourceId, 'src1');
      expect(saved.content, contains('Mitosis'));

      expect(sourceRepo.sources['src1']!.generatedStudyGuideId, saved.id);
      expect(find.text('Study guide ready'), findsOneWidget);
      expect(find.text('Key Concepts'), findsOneWidget);
      expect(find.text('- Mitosis\n- Meiosis'), findsOneWidget);
    });

    testWidgets('guards generation when the source has no extracted text',
        (tester) async {
      final source = Source(
        id: 'src1',
        title: 'Empty Source',
        type: SourceType.pdf,
        processingStatus: 'completed',
        extractedText: '   ',
        createdAt: DateTime(2024, 1, 15),
      );
      final sourceRepo = _FakeSourceRepo({'src1': source});
      final guideRepo = _FakeStudyGuideRepo();
      final llm = _FakeLlmService();
      final generator =
          StudyGuideGenerator(llmService: llm, repository: guideRepo);

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          studyGuideRepo: guideRepo,
          generator: generator,
        ),
      );

      final button = find.text('Generate study guide');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(llm.chatCalls, 0);
      expect(guideRepo.stored, isEmpty);
      expect(
        find.textContaining('no extracted text yet'),
        findsOneWidget,
      );
    });

    testWidgets('shows a clear error and keeps the screen usable on LLM failure',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithText()});
      final guideRepo = _FakeStudyGuideRepo();
      final llm = _FakeLlmService()..forcedResult = Result.failure('model down');
      final generator =
          StudyGuideGenerator(llmService: llm, repository: guideRepo);

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          studyGuideRepo: guideRepo,
          generator: generator,
        ),
      );

      final button = find.text('Generate study guide');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(guideRepo.stored, isEmpty);
      expect(
        find.text('Could not generate a study guide. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Generate study guide'), findsOneWidget);
      expect(find.text('Biology Textbook'), findsOneWidget);
    });

    testWidgets(
        'does not revert a topic edit made while the guide is generating (#1316)',
        (tester) async {
      final original = sourceWithText();
      final sourceRepo = _FakeSourceRepo({'src1': original});
      final guideRepo = _FakeStudyGuideRepo();
      final llm = _FakeLlmService()..response = '# Guide';
      // Concurrent write: another surface saves a new topic while the LLM
      // call is in flight, after the screen captured its snapshot.
      llm.onChat = () {
        sourceRepo.sources['src1'] = original.copyWith(topicId: 'top2');
      };
      final generator =
          StudyGuideGenerator(llmService: llm, repository: guideRepo);

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          studyGuideRepo: guideRepo,
          generator: generator,
        ),
      );

      final button = find.text('Generate study guide');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      final saved = sourceRepo.sources['src1']!;
      expect(saved.topicId, 'top2',
          reason: 'the newer topic must not be reverted by the stale snapshot');
      expect(saved.generatedStudyGuideId, guideRepo.stored.single.id);
    });

    testWidgets(
        'does not adopt the merged source when linking the guide fails (#1316)',
        (tester) async {
      final original = sourceWithText();
      final sourceRepo = _FakeSourceRepo({'src1': original})..failOnSave = true;
      final guideRepo = _FakeStudyGuideRepo();
      final llm = _FakeLlmService()..response = '# Guide';
      llm.onChat = () {
        sourceRepo.sources['src1'] = original.copyWith(topicId: 'top2');
      };
      final generator =
          StudyGuideGenerator(llmService: llm, repository: guideRepo);

      await _pumpLoaded(
        tester,
        _buildWidget(
          sourceRepo: sourceRepo,
          studyGuideRepo: guideRepo,
          generator: generator,
        ),
      );

      final button = find.text('Generate study guide');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      // The failed back-link write must leave the stored source untouched...
      expect(sourceRepo.sources['src1']!.topicId, 'top2');
      expect(sourceRepo.sources['src1']!.generatedStudyGuideId, anyOf(isNull, isEmpty));
      // ...but the guide itself was persisted and is still shown.
      expect(guideRepo.stored, hasLength(1));
      expect(find.text('Guide'), findsOneWidget);
    });
  });
}
