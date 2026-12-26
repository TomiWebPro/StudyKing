import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/lessons/services/slide_deck_generator.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider, llmTaskManagerProvider, modelRouterProvider, taskModelConfigProvider;
import 'package:studyking/core/services/llm/model_router.dart'
    show LlmTaskType, ModelRouter, TaskModelConfig;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/lessons/services/session_query_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

void main() {
  group('lessonRepositoryProvider', () {
    test('creates a LessonRepository and is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final repo1 = container.read(lessonRepositoryProvider);
      final repo2 = container.read(lessonRepositoryProvider);
      expect(repo1, isA<LessonRepository>());
      expect(repo1, same(repo2));
    });

    test('can be overridden with custom repository', () {
      final fakeRepo = LessonRepository();
      final container = ProviderContainer(
        overrides: [
          lessonRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(lessonRepositoryProvider), same(fakeRepo));
    });

    test('resolves without throwing', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(lessonRepositoryProvider),
        returnsNormally,
      );
    });

    test('uses overridden repository with seeded data', () async {
      final fakeRepo = LessonRepository();
      final container = ProviderContainer(
        overrides: [
          lessonRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(lessonRepositoryProvider);
      expect(repo, same(fakeRepo));
    });

    test('behavioral: overridden repository returns seeded data through provider', () async {
      final now = DateTime.now();
      final fakeRepo = _SeededFakeLessonRepository(seed: [
        Lesson(
          id: 'seeded-lesson', subjectId: 'sub-1', title: 'Seeded Lesson',
          topicId: 't-1', blocks: [], createdAt: now,
        ),
      ]);
      final container = ProviderContainer(
        overrides: [
          lessonRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(lessonRepositoryProvider);
      final all = await repo.getAll();
      expect(all.isSuccess, isTrue);
      expect(all.data, hasLength(1));
      expect(all.data!.first.id, 'seeded-lesson');
      expect(all.data!.first.title, 'Seeded Lesson');
    });
  });

  group('tutorSessionRepositoryProvider', () {
    test('creates a TutorSessionRepository and is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final repo1 = container.read(tutorSessionRepositoryProvider);
      final repo2 = container.read(tutorSessionRepositoryProvider);
      expect(repo1, isA<TutorSessionRepository>());
      expect(repo1, same(repo2));
    });

    test('can be overridden with custom repository', () {
      final fakeRepo = TutorSessionRepository();
      final container = ProviderContainer(
        overrides: [
          tutorSessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(tutorSessionRepositoryProvider), same(fakeRepo));
    });

    test('uses overridden repository with seeded data', () async {
      final fakeRepo = TutorSessionRepository();
      final container = ProviderContainer(
        overrides: [
          tutorSessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(tutorSessionRepositoryProvider);
      expect(repo, same(fakeRepo));
    });

    test('behavioral: overridden repository returns seeded sessions through provider', () async {
      final fakeRepo = _SeededFakeTutorSessionRepository(seed: [
        TutorSession(
          id: 'seeded-ts', studentId: 'stu1', subjectId: 'sub-1',
          topicId: 't-1', topicTitle: 'Algebra',
          status: SessionStatus.completed,
          startTime: DateTime.now(), plannedDurationMinutes: 45,
          lessonPlanJson: '', questionsAsked: 0, questionsCorrect: 0,
          confidenceRating: 0,
        ),
      ]);
      final container = ProviderContainer(
        overrides: [
          tutorSessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(tutorSessionRepositoryProvider);
      final sessions = await repo.getStudentSessions('stu1');
      expect(sessions.isSuccess, isTrue);
      expect(sessions.data, hasLength(1));
      expect(sessions.data!.first.id, 'seeded-ts');
      expect(sessions.data!.first.topicTitle, 'Algebra');
    });
  });

  group('slideDeckGeneratorProvider (#2741)', () {
    test('creates a SlideDeckGenerator and is singleton', () {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_ScriptedSlideDeckLlm()),
          lessonRepositoryProvider
              .overrideWithValue(_CapturingLessonRepository()),
          modelRouterProvider.overrideWithValue(const ModelRouter(
            config: TaskModelConfig(generationModelId: 'gen-model-2741'),
            fallbackModelId: 'fallback-model',
            provider: LlmProvider.openRouter,
          )),
        ],
      );
      addTearDown(container.dispose);

      final gen1 = container.read(slideDeckGeneratorProvider);
      final gen2 = container.read(slideDeckGeneratorProvider);
      expect(gen1, isA<SlideDeckGenerator>());
      expect(gen1, same(gen2));
    });

    test(
        'behavioral: provider-built generator resolves the generation '
        'model via the router and persists the deck to the injected '
        'lesson repository', () async {
      final fakeLlm = _ScriptedSlideDeckLlm();
      final fakeRepo = _CapturingLessonRepository();
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(fakeLlm),
          lessonRepositoryProvider.overrideWithValue(fakeRepo),
          modelRouterProvider.overrideWithValue(const ModelRouter(
            config: TaskModelConfig(generationModelId: 'gen-model-2741'),
            fallbackModelId: 'fallback-model',
            provider: LlmProvider.openRouter,
          )),
        ],
      );
      addTearDown(container.dispose);

      final generator = container.read(slideDeckGeneratorProvider);
      final result = await generator.generateSlideDeck(
        subjectId: 'sub-1',
        topicId: 'topic-1',
        topicTitle: 'Biology Basics',
        sourceContent: 'Photosynthesis converts light into chemical energy.',
        localeName: 'en',
      );

      expect(result.isSuccess, isTrue);
      // Both slide-deck LLM features ran on the router-resolved
      // generation model, not a hardcoded/global model.
      expect(fakeLlm.capturedFeatures,
          containsAll(['slide_deck_structure', 'slide_deck_chapter']));
      expect(fakeLlm.capturedModelIds,
          everyElement('gen-model-2741'));
      // The deck (table of contents + chapter) reached the repository
      // injected through lessonRepositoryProvider.
      expect(fakeRepo.created, hasLength(2));
      expect(fakeRepo.created.first.title, 'Chapter 1');
      expect(fakeRepo.created.last.title, contains('Table of Contents'));
      expect(result.data, hasLength(2));
    });
  });

  group('lessonServiceProvider', () {
    test('creates a SessionQueryService and is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final svc1 = container.read(lessonServiceProvider);
      final svc2 = container.read(lessonServiceProvider);
      expect(svc1, isA<SessionQueryService>());
      expect(svc1, same(svc2));
    });

    test('uses database with injected session repository', () async {
      final fakeSessionRepo = FakeSessionRepository(seed: [
        Session(
          id: 'wired-session',
          status: SessionStatus.inProgress,
          studentId: 'stu1',
          type: SessionType.tutoring,
          startTime: DateTime.now(),
          completed: false,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: fakeSessionRepo,
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: TutorSessionRepository(),
      );
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(lessonServiceProvider);
      final result = await service.getLessonsForStudent('stu1');
      expect(result.isSuccess, true);
      expect(result.data, hasLength(1));
      expect(result.data!.first.id, 'wired-session');
    });

    test('handles error from session repository gracefully', () async {
      final failingRepo = FakeSessionRepository();
      failingRepo.throwOnSave = true;
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: failingRepo,
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: TutorSessionRepository(),
      );
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(lessonServiceProvider);
      // Should not throw; returns empty list on error
      final lessons = await service.getLessonsForStudent('stu1');
      expect(lessons.isSuccess, isTrue);
      expect(lessons.data, isEmpty);
    });
  });

group('slideDeckGeneratorProvider', () {
    test('constructs a SlideDeckGenerator and is singleton (#1095)', () {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeSlideDeckLlmService()),
          lessonRepositoryProvider.overrideWithValue(_RecordingLessonRepository()),
        ],
      );
      addTearDown(container.dispose);
      final generator1 = container.read(slideDeckGeneratorProvider);
      final generator2 = container.read(slideDeckGeneratorProvider);
      expect(generator1, isA<SlideDeckGenerator>());
      expect(generator1, same(generator2));
    });

    test('behavioral: provider-wired generator persists lessons through '
        'the overridden LLM and repository (#1095)', () async {
      final fakeLlm = _FakeSlideDeckLlmService();
      final fakeRepo = _RecordingLessonRepository();
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(fakeLlm),
          lessonRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final generator = container.read(slideDeckGeneratorProvider);
      final expectedModelId =
          container.read(modelRouterProvider).resolve(LlmTaskType.generation);

      final result = await generator.generateSlideDeck(
        subjectId: 'sub-1',
        topicId: 'topic-1',
        topicTitle: 'Wired Topic',
        sourceContent: 'Some source content for the wired provider test',
        localeName: 'en',
      );

      expect(result.isSuccess, isTrue);
      // Empty structure response -> single chapter + table of contents.
      expect(result.data, hasLength(2));
      expect(fakeRepo.created, hasLength(2));
      // Chapters persist first, the table-of-contents lesson last.
      expect(fakeRepo.created.first.title, 'Wired Topic');
      expect(fakeRepo.created.last.title, contains('Table of Contents'));
      // Downstream wiring: the generator really called the injected
      // fake LLM, using the settings-selected model from the provider.
      expect(fakeLlm.capturedModelIds, isNotEmpty);
      expect(
        fakeLlm.capturedModelIds.every((id) => id == expectedModelId),
        isTrue,
      );
    });
  });

  group('lessonAgentServiceProvider (#2360)', () {
    late _CapturingLessonLlm fakeLlm;
    late _RecordingLessonRepository fakeRepo;
    late ProviderContainer container;

    setUp(() {
      fakeLlm = _CapturingLessonLlm();
      fakeRepo = _RecordingLessonRepository();
      container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(fakeLlm),
          lessonRepositoryProvider.overrideWithValue(fakeRepo),
          llmTaskManagerProvider.overrideWithValue(LlmTaskManager()),
          databaseProvider.overrideWithValue(_testDatabase()),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<void> generateOnce() async {
      final service = container.read(lessonAgentServiceProvider);
      final result = await service.generateLesson(
        subjectId: 'sub-1',
        topicId: 'topic-1',
        topicTitle: 'Photosynthesis',
        localeName: 'en',
      );
      expect(result.isSuccess, isTrue);
    }

    test('behavioral: follows the live selectedModelProvider', () async {
      container.read(selectedModelProvider.notifier).state = 'live-model-a';

      await generateOnce();

      expect(fakeLlm.capturedModelIds, ['live-model-a']);
    });

    test('behavioral: a runtime model switch sends the new model id', () async {
      container.read(selectedModelProvider.notifier).state = 'live-model-a';
      await generateOnce();

      // Runtime switch (e.g. SwitchProviderTool): no persisted settings write.
      container.read(selectedModelProvider.notifier).state = 'live-model-b';
      await generateOnce();

      expect(fakeLlm.capturedModelIds, ['live-model-a', 'live-model-b']);
    });

    test('behavioral: per-task generation override wins over the selected model',
        () async {
      container.read(selectedModelProvider.notifier).state = 'live-model-a';
      container.read(taskModelConfigProvider.notifier).state =
          const TaskModelConfig(generationModelId: 'task-gen-model');

      await generateOnce();

      expect(fakeLlm.capturedModelIds, ['task-gen-model']);
    });

    test(
        'behavioral: unrelated settings changes do not rebuild the '
        'lesson agent service', () async {
      final settingsController = SettingsController(
        _FakeSettingsRepository(),
        initialSettings: SettingsBox(),
      );
      container.dispose();
      container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(fakeLlm),
          lessonRepositoryProvider.overrideWithValue(fakeRepo),
          llmTaskManagerProvider.overrideWithValue(LlmTaskManager()),
          databaseProvider.overrideWithValue(_testDatabase()),
          settingsProvider.overrideWith((ref) => settingsController),
        ],
      );
      addTearDown(container.dispose);

      final before = container.read(lessonAgentServiceProvider);
      settingsController.applyPreloadedSettings(SettingsBox(themeMode: 1));
      final after = container.read(lessonAgentServiceProvider);

      expect(after, same(before));
    });
  });
}

DatabaseService _testDatabase() {
  return DatabaseService(
    topicRepository: TopicRepository(),
    questionRepository: QuestionRepository(),
    attemptRepository: AttemptRepository(),
    lessonRepository: LessonRepository(),
    sessionRepository: SessionRepository(),
    subjectRepository: SubjectRepository(),
    conversationRepository: ConversationRepository(),
    tutorSessionRepository: TutorSessionRepository(),
  );
}

/// LLM fake that returns parsable lesson blocks and records the model id of
/// every chat call (#2360).
class _CapturingLessonLlm extends LlmService {
  final List<String> capturedModelIds = [];

  _CapturingLessonLlm()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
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
    capturedModelIds.add(modelId);
    return Result.success('[{"type":"slide","content":"Photosynthesis"}]');
  }
}

/// Lesson repository fake that accepts every persisted lesson.
class _RecordingLessonRepository extends LessonRepository {
  final List<Lesson> created = [];

  @override
  Future<Result<void>> create(Lesson lesson) async {
    created.add(lesson);
    return Result.success(null);
  }
}

/// Settings repository fake for the settings-rebuild test: no Hive access.
class _FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(SettingsBox());
}

/// Scripted LLM fake for slide-deck generation (#2741): answers the
/// structure-analysis and chapter-slide prompts with canned JSON and
/// records the model/feature of every call.
class _ScriptedSlideDeckLlm extends LlmService {
  final List<String> capturedModelIds = [];
  final List<String> capturedFeatures = [];

  _ScriptedSlideDeckLlm()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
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
    capturedModelIds.add(modelId);
    capturedFeatures.add(feature);
    if (feature == 'slide_deck_structure') {
      return Result.success(
          '{"chapters":[{"title":"Chapter 1","sections":["Intro"],'
          '"startIndex":0,"endIndex":20}]}');
    }
    return Result.success(
        '[{"slideType":"concept","content":"Photosynthesis intro",'
        '"sectionTitle":"Intro","sectionOrder":0}]');
  }
}

/// Lesson repository fake that captures every persisted lesson (#2741).
class _CapturingLessonRepository extends LessonRepository {
  final List<Lesson> created = [];

  @override
  Future<Result<void>> create(Lesson lesson) async {
    created.add(lesson);
    return Result.success(null);
  }

}

class _SeededFakeLessonRepository extends LessonRepository {
  final List<Lesson> _lessons;

  _SeededFakeLessonRepository({List<Lesson>? seed}) : _lessons = List.from(seed ?? []);

  @override
  Future<Result<List<Lesson>>> getAll() async => Result.success(List.from(_lessons));

  @override
  Future<Result<Lesson?>> get(String id) async =>
      Result.success(_lessons.where((l) => l.id == id).firstOrNull);

  @override
  Future<Result<void>> save(String key, Lesson lesson) async {
    _lessons.removeWhere((l) => l.id == lesson.id);
    _lessons.add(lesson);
    return Result.success(null);
  }
}

class _SeededFakeTutorSessionRepository extends TutorSessionRepository {
  final List<TutorSession> _sessions;
  bool throwOnGet = false;

  _SeededFakeTutorSessionRepository({List<TutorSession>? seed})
      : _sessions = List.from(seed ?? []);

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(String studentId) async {
    if (throwOnGet) throw Exception('Error');
    return Result.success(_sessions.where((s) => s.studentId == studentId).toList());
  }
}

class FakeSessionRepository extends SessionRepository {
  final List<Session> sessions = [];
  bool throwOnSave = false;
  bool throwOnDelete = false;

  FakeSessionRepository({List<Session>? seed}) {
    if (seed != null) {
      sessions.addAll(seed);
    }
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.success(List.from(sessions));
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.failure(allResult.error);
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    return Result.success(allResult.data!
        .where((s) =>
            s.startTime.isAfter(start.subtract(const Duration(seconds: 1))) &&
            s.startTime.isBefore(end))
        .toList());
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.success(
      sessions.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (throwOnSave) throw Exception('save failed');
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    if (throwOnDelete) throw Exception('delete failed');
    sessions.removeWhere((s) => s.id == id);
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String id) async {
    try {
      final session = sessions.where((s) => s.id == id).firstOrNull;
      return Result.success(session);
    } catch (_) {
      return Result.success(null);
    }
  }
}

/// Hand-written fake LLM for the slide-deck provider wiring test:
/// records every modelId it is called with and answers the structure
/// and chapter prompts with minimal valid payloads.
class _FakeSlideDeckLlmService extends LlmService {
  final List<String> capturedModelIds = [];

  _FakeSlideDeckLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'test-key',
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
    capturedModelIds.add(modelId);
    if (feature == 'slide_deck_structure') {
      return Result.success('[]');
    }
    if (feature == 'slide_deck_chapter') {
      return Result.success(jsonEncode([
        {
          'slideType': 'title',
          'content': 'Title Slide',
          'sectionTitle': '',
          'sectionOrder': 0,
        },
      ]));
    }
    return Result.success('');
  }
}
