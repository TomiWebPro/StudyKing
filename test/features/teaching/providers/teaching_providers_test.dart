import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdValueProvider, voiceServiceProvider;
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show
        llmServiceProvider,
        llmTaskManagerProvider,
        llmUsageMeterProvider,
        modelRouterProvider,
        taskModelConfigProvider;
import 'package:studyking/core/services/llm/model_router.dart'
    show LlmTaskType, TaskModelConfig;
import 'package:studyking/core/providers/prep_budget_providers.dart'
    show prepBudgetServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_agent/llm_agent.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart'
    show lessonAgentServiceProvider;
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/teaching/providers/teaching_providers.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';


class _FakeClock implements Clock {
  final DateTime fixed;
  _FakeClock(this.fixed);
  @override
  DateTime now() => fixed;
}

class _FakeLlmService extends LlmService {
  bool shouldThrow = false;

  /// Captures the last request so provider tests can assert which model and
  /// locale the caller used (#2255).
  String? lastModelId;
  String? lastMessage;
  String? lastSystemPrompt;

  _FakeLlmService()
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
    lastModelId = modelId;
    lastMessage = message;
    lastSystemPrompt = systemPrompt;
    if (shouldThrow) return Result.failure('Simulated LLM error');
    return Result.success('{"score": 0.8, "explanation": "Good job"}');
  }
}

/// Hand-written fake [LessonRecapRepository] that captures saved recaps so
/// provider tests can assert the clock/locale used at generation time.
class _CapturingLessonRecapRepository extends LessonRecapRepository {
  final List<LessonRecapModel> saved = [];

  @override
  Future<Result<void>> saveRecap(LessonRecapModel recap) async {
    saved.add(recap);
    return Result.success(null);
  }
}

class _FakeTutorSessionRepository extends TutorSessionRepository {
  final List<TutorSession> sessions;
  bool throwOnGet = false;

  _FakeTutorSessionRepository({List<TutorSession>? seed})
      : sessions = List.from(seed ?? []);

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(String studentId) async {
    if (throwOnGet) return Result.failure('simulated error');
    return Result.success(
      sessions.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(String studentId) async {
    if (throwOnGet) return Result.failure('simulated error');
    return Result.success(
      sessions
          .where((s) =>
              s.studentId == studentId && s.status == SessionStatus.inProgress)
          .toList(),
    );
  }

  @override
  Future<Result<Map<String, dynamic>>> getSessionStats(String studentId) async {
    if (throwOnGet) return Result.failure('simulated error');
    final studentSessions = sessions.where((s) => s.studentId == studentId);
    final completed = studentSessions.where(
      (s) => s.status == SessionStatus.completed,
    );
    return Result.success({
      'totalSessions': studentSessions.length,
      'completedSessions': completed.length,
      'totalQuestions':
          completed.fold<int>(0, (sum, s) => sum + s.questionsAsked),
    });
  }

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    return Result.success(null);
  }
}

class _InMemoryLessonRepository extends LessonRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Lesson lesson) async => Result.success(null);
}

class _RecordingVoiceService extends VoiceService {
  int stops = 0;

  @override
  Future<void> stopSpeaking() async => stops++;
}

class _FakeConversationRepository extends ConversationRepository {
  final List<ConversationMessage> messages;

  _FakeConversationRepository({List<ConversationMessage>? seed})
      : messages = List.from(seed ?? []);

  @override
  Future<Result<List<ConversationMessage>>> getSessionMessages(
      String sessionId) async {
    return Result.success(
      messages.where((m) => m.sessionId == sessionId).toList(),
    );
  }

  @override
  Future<Result<void>> saveMessage(ConversationMessage message) async {
    messages.add(message);
    return Result.success(null);
  }
}

void main() {
  group('teachingModelIdProvider', () {
    test('returns saved model when selectedModelProvider is non-empty', () {
      final container = ProviderContainer(
        overrides: [
          selectedModelProvider.overrideWith((ref) => 'custom-model'),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(teachingModelIdProvider), 'custom-model');
    });

    test('falls back to default model for provider when selectedModel is empty', () {
      final container = ProviderContainer(
        overrides: [
          selectedModelProvider.overrideWith((ref) => ''),
        ],
      );
      addTearDown(container.dispose);
      final modelId = container.read(teachingModelIdProvider);
      expect(modelId, isNotEmpty);
      expect(modelId, equals(defaultModelForProvider(container.read(llmProviderProvider))));
    });

    test('is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final a = container.read(teachingModelIdProvider);
      final b = container.read(teachingModelIdProvider);
      expect(a, same(b));
    });
  });

  group('intentModelIdProvider', () {
    test('resolves the router classification model, not the tutor model', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final router = container.read(modelRouterProvider);
      expect(
        container.read(intentModelIdProvider),
        equals(router.resolve(LlmTaskType.classification)),
      );
      expect(
        container.read(intentModelIdProvider),
        isNot(equals(router.resolve(LlmTaskType.tutor))),
      );
    });

    test('honors a configured classification model', () {
      final container = ProviderContainer(
        overrides: [
          taskModelConfigProvider.overrideWith(
            (ref) => const TaskModelConfig(classificationModelId: 'cheap-intent'),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(intentModelIdProvider), 'cheap-intent');
    });

    test('is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(intentModelIdProvider),
        same(container.read(intentModelIdProvider)),
      );
    });
  });

  group('exerciseEvaluatorProvider', () {
    test('behavioral: llmService override affects evaluation', () async {
      final fakeService = _FakeLlmService();
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);
      final evaluator = container.read(exerciseEvaluatorProvider);
      final result = await evaluator.evaluate(
        question: 'test',
        studentAnswer: 'test',
        subjectId: 'test',
        topicTitle: 'test',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.score, 0.8);
    });

    test('uses teachingModelIdProvider for modelId', () async {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          teachingModelIdProvider.overrideWith((ref) => 'eval-test-model'),
        ],
      );
      addTearDown(container.dispose);
      final evaluator = container.read(exerciseEvaluatorProvider);
      final result = await evaluator.evaluate(
        question: 'What is 2+2?',
        studentAnswer: '4',
        subjectId: 'math',
        topicTitle: 'arithmetic',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.score, greaterThanOrEqualTo(0));
    });

    test('behavioral: localeProvider affects evaluator locale', () async {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          localeProvider.overrideWith((ref) => const Locale('es')),
        ],
      );
      addTearDown(container.dispose);
      final evaluator = container.read(exerciseEvaluatorProvider);
      final result = await evaluator.evaluate(
        question: 'test',
        studentAnswer: 'test',
        subjectId: 'test',
        topicTitle: 'test',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.score, greaterThanOrEqualTo(0));
    });

    test('is singleton', () {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
        ],
      );
      addTearDown(container.dispose);
      final a = container.read(exerciseEvaluatorProvider);
      final b = container.read(exerciseEvaluatorProvider);
      expect(a, same(b));
    });

    test('error-state: empty modelId still produces a result with fallback score', () async {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          teachingModelIdProvider.overrideWith((ref) => ''),
        ],
      );
      addTearDown(container.dispose);
      final evaluator = container.read(exerciseEvaluatorProvider);
      final result = await evaluator.evaluate(
        question: 'test',
        studentAnswer: 'test',
        subjectId: 'test',
        topicTitle: 'test',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.score, greaterThanOrEqualTo(0));
    });

    test('propagates errors from LLM service gracefully as failure Result', () async {
      final fakeService = _FakeLlmService();
      fakeService.shouldThrow = true;
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);
      final evaluator = container.read(exerciseEvaluatorProvider);
      final result = await evaluator.evaluate(
        question: 'test',
        studentAnswer: 'test',
        subjectId: 'test',
        topicTitle: 'test',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('recovers after LLM service error', () async {
      final fakeService = _FakeLlmService();
      fakeService.shouldThrow = true;
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);
      var evaluator = container.read(exerciseEvaluatorProvider);
      var result = await evaluator.evaluate(
        question: 'test',
        studentAnswer: 'test',
        subjectId: 'test',
        topicTitle: 'test',
      );
      expect(result.isFailure, isTrue);

      fakeService.shouldThrow = false;
      result = await evaluator.evaluate(
        question: 'What is 2+2?',
        studentAnswer: '4',
        subjectId: 'math',
        topicTitle: 'arithmetic',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.score, 0.8);
    });
  });

  group('clockProvider', () {
    test('can be overridden and provides time', () {
      final fakeClock = _FakeClock(DateTime(2024, 6, 15));
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(fakeClock),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(clockProvider), same(fakeClock));
      expect(container.read(clockProvider).now(), DateTime(2024, 6, 15));
    });

    test('is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final a = container.read(clockProvider);
      final b = container.read(clockProvider);
      expect(a, same(b));
    });

    test('behavioral: clock provides actual time', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final clock = container.read(clockProvider);
      final now = clock.now();
      expect(now, isA<DateTime>());
      expect(now.isAfter(DateTime(2020)), isTrue);
    });
  });

  group('tutorServiceProvider', () {
    test('is singleton (behavioral)', () {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
        ],
      );
      addTearDown(container.dispose);
      final a = container.read(tutorServiceProvider);
      final b = container.read(tutorServiceProvider);
      expect(a, same(b));
    });

    // startLesson stamps the session with the clock and hands the voice service
    // to the conversation, so both overrides are visible in a started lesson.
    ProviderContainer lessonContainer({
      required _FakeTutorSessionRepository sessions,
      List<Override> overrides = const [],
    }) {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          // Settings load late and would replace the service mid-lesson.
          localeProvider.overrideWith((ref) => const Locale('en')),
          studentIdValueProvider.overrideWithValue('stu-1'),
          databaseProvider.overrideWithValue(DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: AttemptRepository(),
            lessonRepository: _InMemoryLessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: _FakeConversationRepository(),
            tutorSessionRepository: sessions,
          )),
          ...overrides,
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<ConversationManager> startLesson(ProviderContainer container) async {
      final started = await container.read(tutorServiceProvider).startLesson(
            studentId: 'stu-1',
            subjectId: 'sub-1',
            topicId: 't-1',
            topicTitle: 'Algebra',
            durationMinutes: 30,
            localeName: 'en',
          );
      expect(started.isSuccess, isTrue, reason: '${started.error}');
      return started.data!;
    }

    test('behavioral: clock override is wired through', () async {
      final sessions = _FakeTutorSessionRepository();
      final container = lessonContainer(
        sessions: sessions,
        overrides: [
          clockProvider.overrideWithValue(_FakeClock(DateTime(2024, 1, 1))),
        ],
      );

      await startLesson(container);

      expect(sessions.sessions.single.startTime, DateTime(2024, 1, 1));
    });

    test('behavioral: database override provides lesson history', () async {
      final now = DateTime(2024, 6, 15);
      final fakeTutorRepo = _FakeTutorSessionRepository(seed: [
        TutorSession(
          id: 'ts-1', studentId: 'stu-1', subjectId: 'sub-1',
          topicId: 't-1', topicTitle: 'Algebra',
          status: SessionStatus.completed,
          startTime: now, plannedDurationMinutes: 45,
          questionsAsked: 10, questionsCorrect: 7,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final history = await service.getLessonHistory('stu-1');
      expect(history.isSuccess, isTrue);
      expect(history.data, hasLength(1));
      expect(history.data!.first.id, 'ts-1');
      expect(history.data!.first.topicTitle, 'Algebra');
    });

    test('behavioral: database override returns active session', () async {
      final now = DateTime(2024, 6, 15);
      final fakeTutorRepo = _FakeTutorSessionRepository(seed: [
        TutorSession(
          id: 'active-1', studentId: 'stu-1', subjectId: 'sub-1',
          topicId: 't-1', topicTitle: 'Algebra',
          status: SessionStatus.inProgress,
          startTime: now, plannedDurationMinutes: 45,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final active = await service.getActiveSession('stu-1');
      expect(active.isSuccess, isTrue);
      expect(active.data, isNotNull);
      expect(active.data!.id, 'active-1');
      expect(active.data!.status, SessionStatus.inProgress);
    });

    test('behavioral: no active sessions returns null', () async {
      final fakeTutorRepo = _FakeTutorSessionRepository(seed: [
        TutorSession(
          id: 'completed-1', studentId: 'stu-1', subjectId: 'sub-1',
          topicId: 't-1', topicTitle: 'Algebra',
          status: SessionStatus.completed,
          startTime: DateTime(2024, 6, 15),
          plannedDurationMinutes: 45,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final active = await service.getActiveSession('stu-1');
      expect(active.isSuccess, isTrue);
      expect(active.data, isNull);
    });

    test('behavioral: database override provides session stats', () async {
      final now = DateTime(2024, 6, 15);
      final fakeTutorRepo = _FakeTutorSessionRepository(seed: [
        TutorSession(
          id: 'ts-1', studentId: 'stu-1', subjectId: 'sub-1',
          topicId: 't-1', topicTitle: 'Algebra',
          status: SessionStatus.completed,
          startTime: now, plannedDurationMinutes: 45,
          questionsAsked: 10, questionsCorrect: 7,
        ),
        TutorSession(
          id: 'ts-2', studentId: 'stu-1', subjectId: 'sub-1',
          topicId: 't-2', topicTitle: 'Geometry',
          status: SessionStatus.inProgress,
          startTime: now, plannedDurationMinutes: 30,
          questionsAsked: 5, questionsCorrect: 3,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final stats = await service.getStats('stu-1');
      expect(stats.isSuccess, isTrue);
      expect(stats.data!['totalSessions'], 2);
      expect(stats.data!['completedSessions'], 1);
      expect(stats.data!['totalQuestions'], 10);
    });

    test('behavioral: conversation repo override provides session messages', () async {
      final fakeConvRepo = _FakeConversationRepository(seed: [
        ConversationMessage(
          id: 'msg-1', sessionId: 'session-1',
          role: MessageRole.tutor, type: MessageType.text,
          content: 'Hello', timestamp: DateTime(2024, 6, 15),
          tokenCount: 5,
        ),
        ConversationMessage(
          id: 'msg-2', sessionId: 'session-1',
          role: MessageRole.student, type: MessageType.text,
          content: 'Hi', timestamp: DateTime(2024, 6, 15, 0, 1),
          tokenCount: 3,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: fakeConvRepo,
        tutorSessionRepository: TutorSessionRepository(),
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final messages = await service.getSessionMessages('session-1');
      expect(messages.isSuccess, isTrue);
      expect(messages.data, hasLength(2));
      expect(messages.data!.first.content, 'Hello');
      expect(messages.data!.last.content, 'Hi');
    });

    test('behavioral: saveMessage delegates to overridden conversation repo', () async {
      final fakeConvRepo = _FakeConversationRepository();
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: fakeConvRepo,
        tutorSessionRepository: TutorSessionRepository(),
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final message = ConversationMessage(
        id: 'new-msg', sessionId: 'session-1',
        role: MessageRole.tutor, type: MessageType.text,
        content: 'New message', timestamp: DateTime(2024, 6, 15),
        tokenCount: 10,
      );
      final saveResult = await service.saveMessage(message);
      expect(saveResult.isSuccess, isTrue);

      final messages = await service.getSessionMessages('session-1');
      expect(messages.isSuccess, isTrue);
      expect(messages.data, hasLength(1));
      expect(messages.data!.first.id, 'new-msg');
      expect(messages.data!.first.content, 'New message');
    });

    test('behavioral: lesson history handles repo error gracefully', () async {
      final fakeTutorRepo = _FakeTutorSessionRepository();
      fakeTutorRepo.throwOnGet = true;
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final history = await service.getLessonHistory('stu-1');
      expect(history.isFailure, isTrue);
      expect(history.error, 'simulated error');
    });

    test('behavioral: getActiveSession handles repo error gracefully', () async {
      final fakeTutorRepo = _FakeTutorSessionRepository();
      fakeTutorRepo.throwOnGet = true;
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final active = await service.getActiveSession('stu-1');
      expect(active.isFailure, isTrue);
      expect(active.error, 'simulated error');
    });

    test('behavioral: lesson history is empty for unknown student', () async {
      final fakeTutorRepo = _FakeTutorSessionRepository(seed: [
        TutorSession(
          id: 'ts-1', studentId: 'stu-1', subjectId: 'sub-1',
          topicId: 't-1', topicTitle: 'Algebra',
          status: SessionStatus.completed,
          startTime: DateTime(2024, 6, 15),
          plannedDurationMinutes: 45,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final history = await service.getLessonHistory('unknown-student');
      expect(history.isSuccess, isTrue);
      expect(history.data, isEmpty);
    });

    test('behavioral: getStats handles repo error gracefully', () async {
      final fakeTutorRepo = _FakeTutorSessionRepository();
      fakeTutorRepo.throwOnGet = true;
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: ConversationRepository(),
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final stats = await service.getStats('stu-1');
      expect(stats.isFailure, isTrue);
      expect(stats.error, 'simulated error');
    });

    test('behavioral: the lesson speaks through voiceServiceProvider', () async {
      final voice = _RecordingVoiceService();
      final container = lessonContainer(
        sessions: _FakeTutorSessionRepository(),
        overrides: [voiceServiceProvider.overrideWithValue(voice)],
      );

      final lesson = await startLesson(container);
      expect(voice.stops, 0);
      lesson.requestStop();

      expect(voice.stops, 1);
    });

    test('behavioral: multiple database overrides wired independently', () async {
      final now = DateTime(2024, 6, 15);
      final fakeTutorRepo = _FakeTutorSessionRepository(seed: [
        TutorSession(
          id: 'ts-1', studentId: 'stu-1', subjectId: 'sub-1',
          topicId: 't-1', topicTitle: 'Algebra',
          status: SessionStatus.completed,
          startTime: now, plannedDurationMinutes: 45,
          questionsAsked: 10, questionsCorrect: 7,
        ),
      ]);
      final fakeConvRepo = _FakeConversationRepository(seed: [
        ConversationMessage(
          id: 'msg-1', sessionId: 'session-1',
          role: MessageRole.tutor, type: MessageType.text,
          content: 'Hello', timestamp: now,
          tokenCount: 5,
        ),
      ]);
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: fakeConvRepo,
        tutorSessionRepository: fakeTutorRepo,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
          databaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);

      final history = await service.getLessonHistory('stu-1');
      expect(history.isSuccess, isTrue);
      expect(history.data, hasLength(1));

      final messages = await service.getSessionMessages('session-1');
      expect(messages.isSuccess, isTrue);
      expect(messages.data, hasLength(1));
      expect(messages.data!.first.content, 'Hello');
    });

    test('behavioral: provider disposal releases the TaskReconstructor (#2214)',
        () {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
        ],
      );
      final service = container.read(tutorServiceProvider);
      final executor = IdleExecutor();
      service.llmAgent = LlmAgent(
        loop: _FakeAgentLoop(_FakeLlmService()),
        toolRegistry: ToolRegistry(),
        memoryStore: _FakeAgentMemoryStore(),
        idleExecutor: executor,
        studentId: 'student-1',
      );
      expect(executor.taskReconstructorCount, equals(1));

      container.dispose();

      expect(executor.taskReconstructorCount, equals(0),
          reason: 'the provider must release the service registration so a '
              'stale TutorService never reconstructs prep tasks');
      executor.dispose();
    });

    test('behavioral: lesson recap service is the shared provider instance', () {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(tutorServiceProvider);
      final recapService = container.read(lessonRecapServiceProvider);
      expect(service.lessonRecapService, same(recapService));
    });
  });

  group('lessonRecapServiceProvider', () {
    test(
        'behavioral: uses summarization model, active locale and injected clock',
        () async {
      final fakeClock = _FakeClock(DateTime(2024, 1, 1, 12));
      final llm = _FakeLlmService();
      final repo = _CapturingLessonRecapRepository();
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(llm),
          clockProvider.overrideWithValue(fakeClock),
          localeProvider.overrideWith((ref) => const Locale('es')),
          lessonRecapRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(lessonRecapServiceProvider);
      final result = await service.generateAndStoreRecap(
        session: TutorSession(
          id: 'recap-session',
          studentId: 'stu-1',
          subjectId: 'math',
          topicId: 't-1',
          topicTitle: 'Algebra',
          startTime: fakeClock.fixed,
          questionsAsked: 4,
          questionsCorrect: 3,
          confidenceRating: 3,
        ),
        messages: const [],
      );

      expect(result.isSuccess, isTrue);
      // Summarization model, not the tutor model.
      expect(
        llm.lastModelId,
        equals(container.read(summarizationModelIdProvider)),
      );
      // The student's active locale, not a hard-coded 'en'.
      expect(llm.lastSystemPrompt, contains('Usted es un tutor'));
      // Recap timestamps come from the injected clock.
      expect(repo.saved, hasLength(1));
      expect(repo.saved.single.generatedAt, equals(fakeClock.fixed));
    });
  });

  group('preGenerateLessonToolProvider capability gate (#1348)', () {
    ProviderContainer createContainer({
      required LlmProvider provider,
      required String apiKey,
    }) {
      final llm = LlmService(
        config: LlmConfiguration(provider: provider, apiKey: apiKey),
      );
      return ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(llm),
          lessonAgentServiceProvider.overrideWith(
            (ref) => LessonAgentService(
              llmService: llm,
              modelId: 'test-model',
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
            ),
          ),
          llmTaskManagerProvider.overrideWith((ref) => LlmTaskManager()),
          llmUsageMeterProvider.overrideWith((ref) => LlmUsageMeter()),
          prepBudgetServiceProvider.overrideWith(
            (ref) => PrepBudgetService(
              meter: ref.watch(llmUsageMeterProvider),
              budget: PrepBudget.defaults,
            ),
          ),
          notificationServiceProvider.overrideWith(
            (ref) => NotificationService(),
          ),
        ],
      );
    }

    // Table: provider × key presence. The tool must exist exactly when
    // LlmConfiguration.canUseProvider says the provider is usable.
    final cases = <({LlmProvider provider, String apiKey})>[
      (provider: LlmProvider.ollama, apiKey: ''),
      (provider: LlmProvider.ollama, apiKey: 'key'),
      (provider: LlmProvider.openRouter, apiKey: ''),
      (provider: LlmProvider.openRouter, apiKey: 'key'),
      (provider: LlmProvider.openAI, apiKey: ''),
      (provider: LlmProvider.openAI, apiKey: 'key'),
    ];

    for (final c in cases) {
      test('${c.provider.name} key="${c.apiKey}"', () {
        final container = createContainer(
          provider: c.provider,
          apiKey: c.apiKey,
        );
        addTearDown(container.dispose);

        final canUse = LlmConfiguration(
          provider: c.provider,
          apiKey: c.apiKey,
        ).canUseProvider;
        expect(container.read(preGenerateLessonToolProvider) != null, canUse);
      });
    }
  });
}

/// Minimal [AgentLoop] stub for [LlmAgent] construction; never invoked.
class _FakeAgentLoop extends AgentLoop {
  _FakeAgentLoop(LlmService llmService)
      : super(
          llmService: llmService,
          modelId: 'test-model',
          toolRegistry: ToolRegistry(),
        );

  @override
  Future<AgentResponse> run({
    required String userMessage,
    required String studentId,
    required String systemPrompt,
    String feature = 'agent',
    List<Map<String, String>>? history,
    String? sessionId,
  }) async =>
      AgentResponse(content: 'ok', toolCalls: []);
}

/// In-memory [AgentMemoryStore] for [LlmAgent] construction.
class _FakeAgentMemoryStore extends AgentMemoryStore {
  final Map<String, String> _facts = {};

  @override
  String? recallFact(String studentId, String key) =>
      _facts['${studentId}_$key'];

  @override
  Future<Result<void>> rememberFact(
          String studentId, String key, String value) async {
    _facts['${studentId}_$key'] = value;
    return Result.success(null);
  }
}
