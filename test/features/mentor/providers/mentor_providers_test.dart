import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart' show defaultModelForProvider;
import 'package:studyking/core/providers/app_providers.dart' show llmProviderProvider, l10nProvider, selectedModelProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/providers/study_progress_provider.dart' show studyProgressTrackerProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show attemptRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart' show sessionRepositoryProvider;
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/providers/shared_providers.dart' show databaseProvider;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../helpers/fakes.dart' show FakeSessionRepository;

class _FakeAttemptRepo extends AttemptRepository {
  final List<StudentAttempt> _attempts;
  bool shouldThrow = false;
  _FakeAttemptRepo(this._attempts);
  @override
  Future<Result<void>> init() async {
    if (shouldThrow) return Result.failure('init error');
    return Result.success(null);
  }
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    if (shouldThrow) return Result.failure('storage error');
    return Result.success(_attempts);
  }
  @override
  Future<Result<void>> save(String key, StudentAttempt item) async => Result.success(null);
  @override
  Future<Result<StudentAttempt?>> get(String key) async => Result.success(null);
  @override
  Future<Result<List<StudentAttempt>>> getAll() async {
    if (shouldThrow) return Result.failure('storage error');
    return Result.success(_attempts);
  }
  @override
  Future<Result<void>> delete(String key) async => Result.success(null);
}

void main() {
  group('MentorProviders', () {
    test('mentorProgressTrackerProvider is the shared study progress tracker', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(mentorProgressTrackerProvider),
        same(container.read(studyProgressTrackerProvider)),
      );
    });

    test('mentorModelIdProvider returns default model id', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final modelId = container.read(mentorModelIdProvider);
      expect(modelId, isNotEmpty);
    });

    test('mentorModelIdProvider falls back to default model when settings are empty', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.openRouter),
        ],
      );
      addTearDown(container.dispose);

      final modelId = container.read(mentorModelIdProvider);
      expect(modelId, isNotEmpty);
      expect(modelId, equals(defaultModelForProvider(container.read(llmProviderProvider))));
    });

    test('mentorProgressTrackerProvider uses overridden attemptRepo for stats', () async {
      final now = DateTime.now();
      final seededAttempts = [
        StudentAttempt(
          id: 'a1', studentId: 'stu1', questionId: 'q1', subjectId: 'sub1',
          isCorrect: true, timeSpentMs: 5000,
          confidence: 3, userAnswer: 'A', timestamp: now,
        ),
      ];
      final fakeRepo = _FakeAttemptRepo(seededAttempts);
      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(fakeRepo),
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
        ],
      );
      addTearDown(container.dispose);

      final tracker = container.read(mentorProgressTrackerProvider);
      expect(tracker, isA<StudyProgressTracker>());

      final stats = await tracker.getOverallStats('stu1');
      expect(stats.data!['totalAttempts'], 1);
      expect(stats.data!['correctAttempts'], 1);
      expect(stats.data!['accuracy'], 100);
    });

    test('mentorProgressTrackerProvider handles error when attempt repo is missing data', () async {
      final emptyRepo = _FakeAttemptRepo([]);
      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(emptyRepo),
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
        ],
      );
      addTearDown(container.dispose);

      final tracker = container.read(mentorProgressTrackerProvider);
      expect(tracker, isA<StudyProgressTracker>());

      final stats = await tracker.getOverallStats('nonexistent');
      expect(stats.data!['totalAttempts'], 0);
      expect(stats.data!['correctAttempts'], 0);
    });

    test('mentorEngagementNudgeRepoProvider creates EngagementNudgeRepository', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final repo = container.read(mentorEngagementNudgeRepoProvider);
      expect(repo, isA<EngagementNudgeRepository>());
    });

    test('mentorEngagementNudgeRepoProvider is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final a = container.read(mentorEngagementNudgeRepoProvider);
      final b = container.read(mentorEngagementNudgeRepoProvider);
      expect(a, same(b));
    });

    test('mentorEngagementNudgeRepoProvider can be overridden', () {
      final fakeRepo = EngagementNudgeRepository();
      final container = ProviderContainer(
        overrides: [
          mentorEngagementNudgeRepoProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(mentorEngagementNudgeRepoProvider);
      expect(repo, same(fakeRepo));
    });

    test('mentorSessionRepositoryProvider creates SessionRepository', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final repo = container.read(mentorSessionRepositoryProvider);
      expect(repo, isA<SessionRepository>());
    });

    test('mentorSessionRepositoryProvider is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final a = container.read(mentorSessionRepositoryProvider);
      final b = container.read(mentorSessionRepositoryProvider);
      expect(a, same(b));
    });

    test('mentorSessionRepositoryProvider can be overridden', () {
      final fakeRepo = SessionRepository();
      final container = ProviderContainer(
        overrides: [
          mentorSessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(mentorSessionRepositoryProvider);
      expect(repo, same(fakeRepo));
    });

    test('mentorLessonRecapRepositoryProvider creates a LessonRecapRepository',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final repo = container.read(mentorLessonRecapRepositoryProvider);
      expect(repo, isA<LessonRecapRepository>());
    });

    test('mentorLessonRecapRepositoryProvider is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final a = container.read(mentorLessonRecapRepositoryProvider);
      final b = container.read(mentorLessonRecapRepositoryProvider);
      expect(a, same(b));
    });

    test('mentorLessonRecapRepositoryProvider can be overridden', () {
      final fakeRepo = LessonRecapRepository();
      final container = ProviderContainer(
        overrides: [
          mentorLessonRecapRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(mentorLessonRecapRepositoryProvider);
      expect(repo, same(fakeRepo));
    });

    test('mentorConversationRepositoryProvider uses the database conversation repository (#665)',
        () {
      final conversationRepo = ConversationRepository();
      final db = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: QuestionRepository(),
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: SessionRepository(),
        subjectRepository: SubjectRepository(),
        conversationRepository: conversationRepo,
        tutorSessionRepository: TutorSessionRepository(),
      );
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      expect(
        container.read(mentorConversationRepositoryProvider),
        same(conversationRepo),
      );
    });

    test('mentorModelIdProvider uses saved model when selectedModel is non-empty', () async {
      final container = ProviderContainer(
        overrides: [
          selectedModelProvider.overrideWith((ref) => 'custom-model'),
        ],
      );
      addTearDown(container.dispose);

      final modelId = container.read(mentorModelIdProvider);
      expect(modelId, equals('custom-model'));
    });

    test('mentorModelIdProvider wired correctly with llmProviderProvider fallback', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.ollama),
        ],
      );
      addTearDown(container.dispose);

      final modelId = container.read(mentorModelIdProvider);
      expect(modelId, equals(defaultModelForProvider(LlmProvider.ollama)));
    });

    test('mentorProgressTrackerProvider handles error from attempt repo', () async {
      final now = DateTime.now();
      final seededAttempts = [
        StudentAttempt(
          id: 'a1', studentId: 'stu1', questionId: 'q1', subjectId: 'sub1',
          isCorrect: true, timeSpentMs: 5000,
          confidence: 3, userAnswer: 'A', timestamp: now,
        ),
      ];
      final fakeRepo = _FakeAttemptRepo(seededAttempts);
      fakeRepo.shouldThrow = true;
      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(fakeRepo),
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
        ],
      );
      addTearDown(container.dispose);

      final tracker = container.read(mentorProgressTrackerProvider);
      final stats = await tracker.getOverallStats('stu1');
      expect(stats.isFailure, isTrue);
    });

    test('mentorProgressTrackerProvider recovers after error', () async {
      final now = DateTime.now();
      final seededAttempts = [
        StudentAttempt(
          id: 'a1', studentId: 'stu1', questionId: 'q1', subjectId: 'sub1',
          isCorrect: true, timeSpentMs: 5000,
          confidence: 3, userAnswer: 'A', timestamp: now,
        ),
      ];
      final fakeRepo = _FakeAttemptRepo(seededAttempts);

      fakeRepo.shouldThrow = true;
      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(fakeRepo),
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
        ],
      );
      addTearDown(container.dispose);

      final tracker = container.read(mentorProgressTrackerProvider);
      var stats = await tracker.getOverallStats('stu1');
      expect(stats.isFailure, isTrue);

      fakeRepo.shouldThrow = false;
      stats = await tracker.getOverallStats('stu1');
      expect(stats.data!['totalAttempts'], 1);
      expect(stats.data!['correctAttempts'], 1);
      expect(stats.data!['accuracy'], 100);
    });

    ProviderContainer newStudentContainer() {
      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepo([])),
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<String> firstAdvice(ProviderContainer container) async {
      final advice = await container
          .read(mentorProgressTrackerProvider)
          .getRecommendations('stu1');
      return advice.data!.first['message'] as String;
    }

    final en = lookupAppLocalizations(const Locale('en'));
    final es = lookupAppLocalizations(const Locale('es'));

    test('mentorProgressTrackerProvider follows a language change', () async {
      final container = newStudentContainer();
      expect(await firstAdvice(container), en.mentorNoPracticeData);

      container.read(l10nProvider.notifier).state = es;
      await Future<void>.delayed(Duration.zero);

      expect(await firstAdvice(container), es.mentorNoPracticeData);
    });

    test('mentorProgressTrackerProvider falls back to English when l10nProvider is reset', () async {
      final container = newStudentContainer();
      container.read(l10nProvider.notifier).state = es;
      await Future<void>.delayed(Duration.zero);
      expect(await firstAdvice(container), es.mentorNoPracticeData);

      container.read(l10nProvider.notifier).state = null;
      await Future<void>.delayed(Duration.zero);

      expect(await firstAdvice(container), en.mentorNoPracticeData);
    });

    // #4054: the focus a student sets "for the next 2 weeks" must survive an
    // app restart - a fresh ProviderContainer over the same persisted store.
    test('syllabus focus survives a ProviderContainer restart (#4054)',
        () async {
      final store = _FakeSyllabusFocusStore();
      final first = ProviderContainer(overrides: [
        syllabusFocusStoreProvider.overrideWithValue(store),
      ]);
      first
          .read(syllabusFocusServiceProvider)
          .setFocus('math-hl', subjectTitle: 'Math AA HL', days: 14);
      await Future<void>.delayed(Duration.zero);
      final expiresAt = first.read(syllabusFocusServiceProvider).expiresAt;
      first.dispose();

      final second = ProviderContainer(overrides: [
        syllabusFocusStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(second.dispose);
      final service = second.read(syllabusFocusServiceProvider);
      expect(service.subjectId, 'math-hl');
      expect(service.subjectTitle, 'Math AA HL');
      expect(service.days, 14);
      expect(service.expiresAt, expiresAt);
      expect(service.hasFocus, isTrue);
    });
  });
}

/// Hand-written in-memory focus store (no mockito/mocktail) - AGENTS.md.
class _FakeSyllabusFocusStore implements SyllabusFocusStore {
  Map<String, dynamic>? saved;

  @override
  Map<String, dynamic>? read() => saved;

  @override
  Future<bool> write(Map<String, dynamic> value) async {
    saved = value;
    return true;
  }

  @override
  Future<bool> clear() async {
    saved = null;
    return true;
  }
}
