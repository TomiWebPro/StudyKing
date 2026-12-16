import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/providers/study_progress_provider.dart'
    show studyProgressTrackerProvider;
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart'
    show StudyProgressTracker;
import 'package:studyking/core/data/repositories/attempt_repository.dart'
    show AttemptRepository;
import 'package:studyking/core/data/models/student_attempt_model.dart'
    show StudentAttempt;
import 'package:studyking/l10n/generated/app_localizations_en.dart'
    show AppLocalizationsEn;
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show mentorServiceProvider;
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;

void main() {
  group('defaultModelForProvider', () {
    test('returns correct default models', () {
      expect(defaultModelForProvider(LlmProvider.openRouter), equals('gemini-2.0-flash'));
      expect(defaultModelForProvider(LlmProvider.ollama), equals('llama3'));
      expect(defaultModelForProvider(LlmProvider.openAI), equals('gpt-4o-mini'));
    });
  });

  group('app providers', () {
    test('themeModeProvider defaults to light', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(themeModeProvider), equals(ThemeMode.light));
    });

    test('fontSizeProvider defaults to 16', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(fontSizeProvider), equals(16.0));
    });

    test('apiKeyProvider defaults to empty', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(apiKeyProvider).reveal(), equals(''));
    });

    test('selectedModelProvider defaults to empty', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(selectedModelProvider), equals(''));
    });

    test('llmProviderProvider defaults to openRouter', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(llmProviderProvider), equals(LlmProvider.openRouter));
    });

    test('apiBaseUrlProvider defaults to openRouter base URL', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(apiBaseUrlProvider), isNotEmpty);
    });

    test('override wiring reads back overridden value', () {
      final container = ProviderContainer(
        overrides: [
          themeModeProvider.overrideWith((ref) => ThemeMode.dark),
        ],
      );
      addTearDown(() => container.dispose());
      expect(container.read(themeModeProvider), equals(ThemeMode.dark));
    });

    test('override wiring does not affect other providers', () {
      final container = ProviderContainer(
        overrides: [
          fontSizeProvider.overrideWith((ref) => 20.0),
        ],
      );
      addTearDown(() => container.dispose());
      expect(container.read(fontSizeProvider), equals(20.0));
      expect(container.read(themeModeProvider), equals(ThemeMode.light));
    });

    test('StateProvider returns same instance from same container', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final theme1 = container.read(themeModeProvider);
      final theme2 = container.read(themeModeProvider);
      expect(theme1, theme2);
    });

    test('localeProvider falls back to en for unsupported locale', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final locale = container.read(localeProvider);
      expect(locale.languageCode, anyOf('en', 'en_US', 'en_GB'));
    });
  });

  group('badgeServiceProvider', () {
    test('behavioral: uses the repository injected via override', () async {
      final repo = _FakeBadgeRepository();
      repo._badges.add(BadgeModel(
        id: 'b1', studentId: 's1', name: 'First Step', description: 'd',
      ));
      final container = ProviderContainer(
        overrides: [
          badgeRepositoryProvider.overrideWithValue(repo),
          notificationServiceProvider
              .overrideWithValue(_FakeNotificationService()),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(badgeServiceProvider).getBadges('s1');

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
      expect(result.data!.first.id, equals('b1'));
    });

    test('behavioral: wires getStats so a first attempt unlocks first_attempt',
        () async {
      // Regression: the provider built BadgeService without getStats, so the
      // stats map was empty, every definition evaluated false, and no badge
      // was ever unlocked through production wiring.
      final tracker = StudyProgressTracker(
        attemptRepo: _FakeAttemptRepository(attempts: [
          StudentAttempt(
            id: 'a1',
            studentId: 's1',
            questionId: 'q_1',
            subjectId: 'sub1',
            isCorrect: true,
            timeSpentMs: 10000,
            timestamp: DateTime.now(),
          ),
        ]),
        l10n: AppLocalizationsEn(),
      );
      final repo = _FakeBadgeRepository();
      final container = ProviderContainer(
        overrides: [
          badgeRepositoryProvider.overrideWithValue(repo),
          notificationServiceProvider
              .overrideWithValue(_FakeNotificationService()),
          studyProgressTrackerProvider.overrideWithValue(tracker),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(badgeServiceProvider).checkAndUnlockBadges('s1');

      expect(result.isSuccess, isTrue);
      expect(
        result.data!.any((b) => b.id == 'first_attempt_s1'),
        isTrue,
      );
      expect(repo.badges, isNotEmpty);
      expect(
        repo.badges.every((b) => b.studentId == 's1'),
        isTrue,
      );
    });

    test('rebuilds when l10nProvider changes so badges localize', () {
      final container = ProviderContainer(
        overrides: [
          badgeRepositoryProvider.overrideWithValue(_FakeBadgeRepository()),
          notificationServiceProvider
              .overrideWithValue(_FakeNotificationService()),
        ],
      );
      addTearDown(container.dispose);

      final en = container.read(badgeServiceProvider);
      container.read(l10nProvider.notifier).state = AppLocalizationsEs();
      final es = container.read(badgeServiceProvider);

      expect(en, isA<BadgeService>());
      expect(es, isNot(same(en)));
    });
  });

  group('engagementSchedulerConfigProvider', () {
    test('behavioral: targets the persisted student id, not "default"',
        () async {
      final container = ProviderContainer(
        overrides: [
          studentIdProvider.overrideWith((ref) async => 'student-42'),
        ],
      );
      addTearDown(container.dispose);

      // Let the async student-id provider resolve before reading the config.
      await container.read(studentIdProvider.future);
      final config = container.read(engagementSchedulerConfigProvider);

      expect(config.studentId, equals('student-42'));
      expect(config.studentId,
          isNot(equals(EngagementSchedulerConfig.fallbackStudentId)));
    });

    test('behavioral: falls back only when the persisted id is empty',
        () async {
      final container = ProviderContainer(
        overrides: [
          studentIdProvider.overrideWith((ref) async => ''),
        ],
      );
      addTearDown(container.dispose);

      await container.read(studentIdProvider.future);

      expect(
        container.read(engagementSchedulerConfigProvider).studentId,
        equals(EngagementSchedulerConfig.fallbackStudentId),
      );
    });
  });

  group('engagementSchedulerProvider (#2271)', () {
    late _RecordingSchedulerNotificationService notif;
    late EngagementScheduler scheduler;

    setUp(() {
      notif = _RecordingSchedulerNotificationService();
      scheduler = EngagementScheduler(
        tracker: StudyProgressTracker(
          attemptRepo: _FakeAttemptRepository(),
          l10n: AppLocalizationsEn(),
        ),
        masteryService: _FakeMasteryForSchedulerProvider(),
        notificationService: notif,
        nudgeRepository: _FakeNudgeRepoForScheduler(),
        adherenceRepository: _FakeAdherenceRepoForScheduler(),
        config: const EngagementSchedulerConfig(studentId: 's1'),
        l10n: AppLocalizationsEn(),
      );
      setAppEngagementScheduler(scheduler);
    });

    tearDown(() {
      setAppEngagementScheduler(null);
      scheduler.dispose();
    });

    test('behavioral: returns the registered app scheduler and propagates '
        'settings so disabled reminders stay silent', () async {
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(_FakeSettingsRepository()),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(engagementSchedulerProvider), same(scheduler));

      // Default settings (reminders on): the revision check notifies.
      await scheduler.runDailyChecksNow();
      expect(notif.revisionTopicNames, ['algebra']);

      // Turning the master reminder switch off must reach the scheduler
      // through the provider — previously the provider scheduler never
      // received settings, so its gates always passed and "Check nudges
      // now" could fire notifications the user had disabled.
      await container
          .read(settingsProvider.notifier)
          .updateSettings(const SettingsUpdate(studyRemindersEnabled: false));
      await Future<void>.delayed(Duration.zero);

      await scheduler.runDailyChecksNow();
      expect(notif.revisionTopicNames, ['algebra']);
    });

    test('behavioral: provider-built scheduler honors settings and uses '
        'the overridden notification service', () async {
      // No canonical scheduler registered: the provider constructs one.
      // It must be seeded with the current settings, keep them current
      // via the settings listener, use the shared (overridden)
      // notification service, and initialize (#2271).
      setAppEngagementScheduler(null);
      final providerNotif = _RecordingSchedulerNotificationService();
      final mastery = _FakeMasteryForSchedulerProvider();
      final adherenceRepo = _FakeAdherenceRepoForScheduler();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(_FakeSettingsRepository()),
          studentIdProvider.overrideWith((ref) async => 's1'),
          notificationServiceProvider.overrideWithValue(providerNotif),
          studyProgressTrackerProvider.overrideWithValue(
            StudyProgressTracker(
              attemptRepo: _FakeAttemptRepository(),
              l10n: AppLocalizationsEn(),
            ),
          ),
          masteryGraphServiceProvider.overrideWithValue(mastery),
          engagementNudgeRepoProvider
              .overrideWithValue(_FakeNudgeRepoForScheduler()),
          engagementAdherenceRepoProvider.overrideWithValue(adherenceRepo),
          planOrchestratorProvider.overrideWithValue(
            PlanAdherenceOrchestrator(
              l10n: AppLocalizationsEn(),
              adherenceRepository: adherenceRepo,
            ),
          ),
          engagementPlannerServiceProvider
              .overrideWithValue(_FakePlannerServiceForScheduler()),
          mentorServiceProvider.overrideWith(
            (ref, studentId) =>
                _FakeMentorServiceForScheduler(masteryService: mastery),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Let the student-id future resolve first so the provider does not
      // rebuild (and replace) the scheduler mid-test.
      await container.read(studentIdProvider.future);

      final providerScheduler = container.read(engagementSchedulerProvider);

      await providerScheduler.runDailyChecksNow();
      expect(providerNotif.revisionTopicNames, ['algebra']);

      await container
          .read(settingsProvider.notifier)
          .updateSettings(const SettingsUpdate(studyRemindersEnabled: false));
      await Future<void>.delayed(Duration.zero);

      // Re-read like production consumers do (settings screen reads the
      // provider at tap time) and verify the gate now blocks the nudge.
      await container.read(engagementSchedulerProvider).runDailyChecksNow();
      expect(providerNotif.revisionTopicNames, ['algebra']);
    });

    test('behavioral: notificationServiceProvider is one shared instance '
        'across containers', () {
      final first = ProviderContainer();
      addTearDown(first.dispose);
      final second = ProviderContainer();
      addTearDown(second.dispose);

      expect(
        first.read(notificationServiceProvider),
        same(second.read(notificationServiceProvider)),
      );
      expect(
        first.read(notificationServiceProvider),
        same(sharedNotificationService),
      );
    });
  });

  group('SettingsController', () {
    late _FakeSettingsRepository fakeRepo;
    late SettingsController controller;

    setUp(() {
      fakeRepo = _FakeSettingsRepository();
      controller = SettingsController(fakeRepo);
    });

    group('initial state', () {
      test('starts with default SettingsBox', () {
        expect(controller.currentState, isA<SettingsBox>());
        expect(controller.currentState.apiKey, isEmpty);
        expect(controller.currentState.themeModeEnum, equals(ThemeMode.system));
      });
    });

    group('updateSettings', () {
      test('updates api key', () async {
        await controller.updateSettings(SettingsUpdate(apiKey: 'new-key'));
        expect(controller.currentState.apiKey, equals('new-key'));
      });

      test('updates theme mode', () async {
        await controller.updateSettings(SettingsUpdate(themeMode: ThemeMode.dark));
        expect(controller.currentState.themeModeEnum, equals(ThemeMode.dark));
      });

      test('updates font size', () async {
        await controller.updateSettings(SettingsUpdate(fontSize: 18.0));
        expect(controller.currentState.fontSize, equals(18.0));
      });

      test('updates multiple fields at once', () async {
        await controller.updateSettings(SettingsUpdate(
          apiKey: 'key',
          fontSize: 20.0,
          studyRemindersEnabled: true,
        ));
        expect(controller.currentState.apiKey, equals('key'));
        expect(controller.currentState.fontSize, equals(20.0));
        expect(controller.currentState.studyRemindersEnabled, isTrue);
      });

      test('handles errors gracefully', () async {
        fakeRepo.shouldThrow = true;
        final result = await controller.updateSettings(SettingsUpdate(apiKey: 'key'));
        expect(result.isFailure, isTrue);
        expect(controller.currentState.apiKey, isEmpty);
      });

      test('persists OCR mode and reports success', () async {
        final result = await controller.updateSettings(const SettingsUpdate(ocrMode: 'fast'));
        expect(result.isSuccess, isTrue);
        expect(controller.currentState.ocrMode, equals('fast'));
      });
    });

    group('saveApiKey', () {
      test('saves and loads api key', () async {
        await controller.saveApiKey('test-key');
        expect(controller.currentState.apiKey, equals('test-key'));
      });

      test('handles errors gracefully', () async {
        fakeRepo.shouldThrow = true;
        await controller.saveApiKey('key');
        expect(controller.currentState.apiKey, isEmpty);
      });
    });

    group('updateStats', () {
      test('updates session count', () async {
        await controller.updateStats(sessionCount: 10);
      });

      test('updates study time', () async {
        await controller.updateStats(studyTimeMs: 3600000);
      });

      test('updates questions count', () async {
        await controller.updateStats(questions: 50);
      });
    });
  });
}

class _FakeSettingsRepository implements SettingsRepository {
  SettingsBox _settings = SettingsBox();
  bool shouldThrow = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<SettingsBox>> getSettings() async {
    if (shouldThrow) return Result.failure('storage error');
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (shouldThrow) return Result.failure('update error');
    _settings = _settings.copyWith(
      apiKey: update.apiKey,
      apiBaseUrl: update.apiBaseUrl,
      selectedModel: update.selectedModel,
      themeModeEnum: update.themeMode,
      fontSize: update.fontSize,
      studyRemindersEnabled: update.studyRemindersEnabled,
      requestTimeoutSeconds: update.requestTimeoutSeconds,
      sessionDurationMinutes: update.sessionDurationMinutes,
      highContrastEnabled: update.highContrastEnabled,
      largeTouchTargets: update.largeTouchTargets,
      reduceMotion: update.reduceMotion,
      revisionRemindersEnabled: update.revisionRemindersEnabled,
      lessonNotificationsEnabled: update.lessonNotificationsEnabled,
      overworkAlertsEnabled: update.overworkAlertsEnabled,
      planAdjustmentNotificationsEnabled: update.planAdjustmentNotificationsEnabled,
      breakDurationSeconds: update.breakDurationSeconds,
      dailyReminderHour: update.dailyReminderHour,
      dailyReminderMinute: update.dailyReminderMinute,
      firstFocusVisit: update.firstFocusVisit,
      dailyReminderEnabled: update.dailyReminderEnabled,
      ocrMode: update.ocrMode,
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveApiKey({required String service, required String key}) async {
    if (shouldThrow) return Result.failure('api key save error');
    _settings = _settings.copyWith(apiKey: key);
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async => Result.success(null);

  @override
  Future<Result<LlmProvider>> getProvider() async => Result.success(LlmProvider.openRouter);

  @override
  Future<Result<String?>> getApiKey({required String service}) async => Result.success(null);

  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async => Result.success(null);

  @override
  Future<Result<UserProfile?>> getProfileData() async => Result.success(null);

  @override
  Future<Result<void>> clearSettings() async => Result.success(null);

  @override
  Future<Result<void>> clearProfile() async => Result.success(null);

  @override
  Future<Result<void>> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  }) async {
    if (shouldThrow) return Result.failure('stats update error');
    return Result.success(null);
  }

  SettingsBox get currentSettings => _settings;
}

class _FakeBadgeRepository implements BadgeRepository {
  final List<BadgeModel> _badges = [];
  Map<String, BadgeModel> _badgeMap = {};

  List<BadgeModel> get badges => List.unmodifiable(_badges);

  @override
  bool get isOpen => true;

  @override
  Future<void> init() async {}

  @override
  Future<Result<List<BadgeModel>>> getByStudent(String studentId) async =>
      Result.success(List<BadgeModel>.from(_badges));

  @override
  Future<Result<Map<String, BadgeModel>>> getBadgeMap(String studentId) async =>
      Result.success(Map<String, BadgeModel>.from(_badgeMap));

  @override
  Future<Result<void>> create(BadgeModel badge) async {
    _badges.add(badge);
    _badgeMap = {for (final b in _badges) b.id: b};
    return Result.success(null);
  }

  @override
  Future<Result<bool>> hasBadge(String studentId, String badgeId) async =>
      Result.success(false);

  @override
  Future<Result<int>> getBadgeCount(String studentId) async =>
      Result.success(_badges.length);

  @override
  Future<void> openBox(String boxName) async {}

  @override
  void attachBox(Box<BadgeModel> box) {}

  @override
  Future<Result<void>> save(String key, BadgeModel item) async =>
      Result.success(null);

  @override
  Future<Result<BadgeModel?>> get(String key) async => Result.success(null);

  @override
  Future<Result<List<BadgeModel>>> getAll() async => Result.success([]);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);

  @override
  List<BadgeModel> filterBy<K>(K Function(BadgeModel) getter, K value) => [];

  @override
  Future<Result<void>> put(String key, BadgeModel item) async =>
      Result.success(null);

  @override
  Box<BadgeModel> get box => throw UnimplementedError();
}

class _FakeNotificationService extends NotificationService {
  @override
  Future<Result<void>> showBadgeUnlocked({
    required int id,
    required String badgeName,
    required String badgeDescription,
  }) async => Result.success(null);
}

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts;

  _FakeAttemptRepository({List<StudentAttempt>? attempts})
      : _attempts = attempts ?? [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success(
          _attempts.where((a) => a.studentId == studentId).toList());
}

/// Notification service stub that records revision nudges and succeeds
/// every init/daily-reminder call without touching platform channels
/// (#2271 settings-gate tests).
class _RecordingSchedulerNotificationService extends NotificationService {
  final List<String> revisionTopicNames = [];

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async =>
      Result.success(null);

  @override
  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    required int daysSinceLastPractice,
  }) async {
    revisionTopicNames.add(topicName);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
  }) async =>
      Result.success(null);

  @override
  Future<Result<void>> cancelNotification(int id) async =>
      Result.success(null);
}

/// Mastery service stub reporting one topic needing review (last attempt
/// 5 days ago), so the scheduler's revision check produces a nudge
/// whenever the settings gate lets it through (#2271).
class _FakeMasteryForSchedulerProvider extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
          {String? subjectId}) async =>
      Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) async {
    final lastAttempt = DateTime.now().subtract(const Duration(days: 5));
    return Result.success([
      MasteryState(
        studentId: studentId,
        topicId: 'algebra',
        lastAttempt: lastAttempt,
        lastUpdated: lastAttempt,
      ),
    ]);
  }
}

/// Nudge repository stub recording created nudges in memory (#2271).
class _FakeNudgeRepoForScheduler extends EngagementNudgeRepository {
  final List<EngagementNudgeModel> created = [];

  @override
  Future<void> init() async {}

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    created.add(model);
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(
          String studentId) async =>
      Result.success(created.where((n) => n.studentId == studentId).toList());
}

/// Adherence repository stub reporting no low-adherence days (#2271).
class _FakeAdherenceRepoForScheduler extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId,
          {double threshold = 0.5}) async =>
      Result.success(0);
}

/// Planner service stub with no scheduled lessons (#2271).
class _FakePlannerServiceForScheduler extends PlannerService {
  @override
  Future<Result<List<Session>>> getScheduledLessons() async =>
      Result.success([]);
}

/// Mentor service stub whose wellbeing check produces no nudges, so the
/// provider-built scheduler's mentor path stays silent in tests (#2271).
class _FakeMentorServiceForScheduler extends MentorService {
  _FakeMentorServiceForScheduler({required super.masteryService})
      : super(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: _FakeAttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: 'test',
            ),
          ),
          progressTracker: StudyProgressTracker(
            attemptRepo: _FakeAttemptRepository(),
            masteryService: _FakeMasteryForSchedulerProvider(),
            l10n: AppLocalizationsEn(),
          ),
          modelId: 'test-model',
          studentId: 's1',
          plannerService: PlannerService(l10n: AppLocalizationsEn()),
          nudgeRepo: _FakeNudgeRepoForScheduler(),
          sessionRepository: SessionRepository(),
          localeName: 'en',
        );

  @override
  Future<Result<List<String>>> checkWellbeingAndGenerateNudges() async =>
      Result.success([]);
}
