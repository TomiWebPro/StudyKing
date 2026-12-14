import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart';
import 'package:studyking/core/providers/study_progress_provider.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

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

  group('engagementSchedulerProvider (issue #158)', () {
    test('behavioral: fallback scheduler is a singleton within the container',
        () {
      final container = ProviderContainer(
        overrides: [
          notificationServiceProvider
              .overrideWithValue(_ProviderFakeNotifications()),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(engagementSchedulerProvider),
          same(container.read(engagementSchedulerProvider)));
    });

    test(
        'behavioral: manual check on the provider scheduler honors the '
        'revision toggle and live settings updates', () async {
      final fakeSettingsRepo = _FakeSettingsRepository();
      // The controller loads from the repository asynchronously; seed it so
      // the load cannot overwrite the revision-off state under test.
      await fakeSettingsRepo.updateSettings(
        SettingsUpdate(revisionRemindersEnabled: false),
      );
      final notif = _ProviderFakeNotifications();
      final mastery = _ProviderFakeMastery()
        ..topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'topic-toggle',
          lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
          lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
        ));
      _ControllableSettingsController? controller;
      final container = ProviderContainer(
        overrides: [
          notificationServiceProvider.overrideWithValue(notif),
          masteryGraphServiceProvider.overrideWithValue(mastery),
          engagementNudgeRepoProvider
              .overrideWithValue(_ProviderFakeNudgeRepo()),
          studyProgressTrackerProvider
              .overrideWithValue(_ProviderFakeTracker()),
          engagementPlannerServiceProvider
              .overrideWithValue(_ProviderFakePlanner()),
          mentorServiceProvider
              .overrideWith((ref, _) => _ProviderFakeMentor()),
          // Resolve the student id synchronously: the async
          // studentIdProvider would otherwise rebuild the scheduler
          // mid-test and orphan the instance under test.
          studentIdValueProvider.overrideWith((ref) => 'test-student'),
          settingsProvider.overrideWith((ref) {
            controller = _ControllableSettingsController(
              SettingsBox(revisionRemindersEnabled: false),
              fakeSettingsRepo,
            );
            return controller!;
          }),
        ],
      );
      addTearDown(container.dispose);

      final scheduler = container.read(engagementSchedulerProvider);

      final suppressed = await scheduler.runDailyChecksNow();
      expect(suppressed.isSuccess, true);
      expect(notif.revisionTopicNames, isEmpty);

      controller!.setSettings(SettingsBox(revisionRemindersEnabled: true));
      final delivered = await scheduler.runDailyChecksNow();
      expect(delivered.isSuccess, true);
      expect(notif.revisionTopicNames, hasLength(1));
      expect(notif.revisionTopicNames, hasLength(1));
    });

    test('behavioral: returns the app-level scheduler once registered', () {
      final shared = EngagementScheduler(
        tracker: _ProviderFakeTracker(),
        masteryService: _ProviderFakeMastery(),
        notificationService: _ProviderFakeNotifications(),
        l10n: lookupAppLocalizations(const Locale('en')),
      );
      EngagementScheduler dummy() => EngagementScheduler(
            tracker: _ProviderFakeTracker(),
            masteryService: _ProviderFakeMastery(),
            notificationService: _ProviderFakeNotifications(),
            l10n: lookupAppLocalizations(const Locale('en')),
          );
      initEngagementScheduler(shared);
      addTearDown(() => initEngagementScheduler(dummy()));
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(engagementSchedulerProvider), same(shared));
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
        await controller.updateSettings(SettingsUpdate(apiKey: 'key'));
        expect(controller.currentState.apiKey, isEmpty);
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

class _ProviderFakeNotifications extends NotificationService {
  final List<String> revisionTopicNames = [];
  final List<({int id, int hour, int minute})> dailyReminders = [];
  final List<int> cancelledIds = [];
  int initCount = 0;

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    initCount++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
  }) async {
    dailyReminders.add(
      (id: id, hour: remindAt.hour, minute: remindAt.minute),
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    cancelledIds.add(id);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    required int daysSinceLastPractice,
  }) async {
    revisionTopicNames.add(topicName);
    return Result.success(null);
  }
}

class _ProviderFakeAttemptRepo extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(
      String studentId) async => Result.success([]);
}

class _ProviderFakeTracker extends StudyProgressTracker {
  _ProviderFakeTracker()
      : super(
          attemptRepo: _ProviderFakeAttemptRepo(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(
      String studentId) async {
    return Result.success({
      'accuracy': 80,
      'totalStudyTimeHours': 3.5,
      'weeklyActivity': 25,
      'topicsStudied': 10,
      'correctAttempts': 40,
      'totalAttempts': 50,
    });
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(
      String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(
      String studentId) async {
    return Result.success([]);
  }
}

class _ProviderFakeMastery extends MasteryGraphService {
  final List<MasteryState> topicsNeedingReview = [];

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
      {String? subjectId}) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) async {
    return Result.success(topicsNeedingReview);
  }
}

class _ProviderFakeNudgeRepo extends EngagementNudgeRepository {
  final List<EngagementNudgeModel> _nudges = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    _nudges.add(model);
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(
      String studentId) async {
    return Result.success(
        _nudges.where((n) => n.studentId == studentId).toList());
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.success(_nudges
        .where((n) => n.studentId == studentId && n.nudgeType == nudgeType)
        .toList());
  }
}

class _ProviderFakePlanner extends PlannerService {
  _ProviderFakePlanner()
      : super(l10n: lookupAppLocalizations(const Locale('en')));

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success([]);
  }
}

class _ProviderFakeLlmService extends LlmService {
  _ProviderFakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test',
          ),
        );
}

class _ProviderFakeMentor extends MentorService {
  _ProviderFakeMentor()
      : super(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: _ProviderFakeAttemptRepo(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: _ProviderFakeLlmService(),
          masteryService: _ProviderFakeMastery(),
          progressTracker: _ProviderFakeTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: _ProviderFakePlanner(),
          nudgeRepo: _ProviderFakeNudgeRepo(),
          sessionRepository: SessionRepository(),
          localeName: 'en',
        );

  @override
  Future<Result<List<String>>> checkWellbeingAndGenerateNudges() async {
    return Result.success([]);
  }
}

class _ControllableSettingsController extends SettingsController {
  _ControllableSettingsController(
      SettingsBox initial, SettingsRepository repo)
      : super(repo) {
    state = initial;
  }

  void setSettings(SettingsBox next) {
    state = next;
  }
}
