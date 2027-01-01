import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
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
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart';
import 'package:studyking/core/services/secure_api_key_service.dart' show ApiCredential;
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/mentor/services/mentor_wellbeing_service.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart'
    show topicRepositoryProvider;
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:studyking/l10n/generated/app_localizations_es.dart';

class _PendingProbeNotificationService extends NotificationService {
  int reads = 0;

  @override
  Future<Result<Set<int>>> pendingNotificationIds() async {
    reads++;
    return Result.success(<int>{});
  }
}

void main() {
  group('defaultModelForProvider', () {
    test('returns correct default models', () {
      expect(defaultModelForProvider(LlmProvider.openRouter),
          equals(openRouterDefaultModel));
      expect(defaultModelForProvider(LlmProvider.ollama), equals('llama3'));
      expect(defaultModelForProvider(LlmProvider.openAI), equals('gpt-4o-mini'));
    });
  });

  group('app providers', () {
    test('the engagement planner can reconcile lesson reminders (#3365)',
        () async {
      final notifications = _PendingProbeNotificationService();
      final container = ProviderContainer(overrides: [
        notificationServiceProvider.overrideWithValue(notifications),
      ]);
      addTearDown(container.dispose);

      await container
          .read(engagementPlannerServiceProvider)
          .reconcileLessonReminders();

      expect(notifications.reads, 1);
    });

    test('shellTabProvider defaults to home', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(shellTabProvider), equals(ShellTab.home));
    });

    test('a tab can be asked for twice', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final asked = <ShellTab>[];
      container.listen(shellTabRequestProvider, (_, request) {
        asked.add(request!.tab);
      });
      for (var i = 0; i < 2; i++) {
        container.read(shellTabRequestProvider.notifier).state =
            ShellTabRequest(ShellTab.practice);
      }
      expect(asked, [ShellTab.practice, ShellTab.practice]);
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
          shellTabProvider.overrideWith((ref) => ShellTab.practice),
        ],
      );
      addTearDown(() => container.dispose());
      expect(container.read(shellTabProvider), equals(ShellTab.practice));
    });

    test('override wiring does not affect other providers', () {
      final container = ProviderContainer(
        overrides: [
          localeProvider.overrideWith((ref) => const Locale('es')),
        ],
      );
      addTearDown(() => container.dispose());
      expect(container.read(localeProvider), equals(const Locale('es')));
      expect(container.read(shellTabProvider), equals(ShellTab.home));
    });

    test('StateProvider returns same instance from same container', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final tab1 = container.read(shellTabProvider);
      final tab2 = container.read(shellTabProvider);
      expect(tab1, tab2);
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
        result.data!.any((b) => b.definitionId == 'first_attempt'),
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

  group('notificationServiceProvider', () {
    test('behavioral: shared instance is localized via l10nProvider wiring',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (MethodCall methodCall) async {
          if (methodCall.method == 'initialize') return true;
          return null;
        },
      );
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            null,
          ));

      final container = ProviderContainer(
        overrides: [
          l10nProvider.overrideWith((ref) => AppLocalizationsEn()),
        ],
      );
      addTearDown(container.dispose);

      // Same instance across reads (provider singleton behavior).
      final first = container.read(notificationServiceProvider);
      expect(identical(first, container.read(notificationServiceProvider)),
          isTrue);

      // The wiring (not the consumer) localizes the service, so a show call
      // through the shared instance succeeds. Fails on master with
      // 'l10n not initialized'.
      final result = await first.showNotification(
        id: 1, title: 'T', body: 'B',
      );
      expect(result.isSuccess, isTrue);
    });

    test('behavioral: falls back to English when l10nProvider is null',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (MethodCall methodCall) async {
          if (methodCall.method == 'initialize') return true;
          return null;
        },
      );
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            null,
          ));

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final result = await container
          .read(notificationServiceProvider)
          .showNotification(id: 1, title: 'T', body: 'B');
      expect(result.isSuccess, isTrue);
    });

    test('behavioral: locale switch re-localizes the shared instance',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final shownArgs = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (MethodCall methodCall) async {
          shownArgs.add('${methodCall.method}:${methodCall.arguments}');
          if (methodCall.method == 'initialize') return true;
          return null;
        },
      );
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            null,
          ));

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Starts on the English fallback (l10nProvider is null).
      await container
          .read(notificationServiceProvider)
          .showSessionComplete(id: 1, minutes: 30);
      expect(shownArgs.join('\n'), contains('Session Complete'));

      // Locale switch must reach the shared instance via the provider's
      // ref.listen wiring, not a rebuild alone.
      container.read(l10nProvider.notifier).state = AppLocalizationsEs();
      await container
          .read(notificationServiceProvider)
          .showSessionComplete(id: 2, minutes: 30);
      expect(shownArgs.join('\n'), contains('Sesión completada'));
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
      expect(config.studentId, isNot(equals('default')));
      expect(config.hasUsableStudentId, isTrue);
    });

    test('behavioral: no fabricated id when the persisted id is empty (#2669)',
        () async {
      final container = ProviderContainer(
        overrides: [
          studentIdProvider.overrideWith((ref) async => ''),
        ],
      );
      addTearDown(container.dispose);

      await container.read(studentIdProvider.future);

      final config = container.read(engagementSchedulerConfigProvider);
      // The config must carry the empty id through (never the legacy
      // fabricated 'default'), so the scheduler refuses to create nudges
      // instead of attributing them to a student that does not exist.
      expect(config.studentId, equals(''));
      expect(config.studentId, isNot(equals('default')));
      expect(config.hasUsableStudentId, isFalse);
      expect(isUsableSchedulerStudentId(config.studentId), isFalse);
    });
  });

  group('engagementSchedulerProvider', () {
    test('behavioral: same single instance across reads in one container',
        () async {
      final notifications = _SchedulerNotifications();
      final container = _makeSchedulerContainer(notifications);
      addTearDown(container.dispose);
      await container.read(studentIdProvider.future);

      final first = container.read(engagementSchedulerProvider);
      final second = container.read(engagementSchedulerProvider);

      expect(second, same(first));
    });

    test('behavioral: the running scheduler survives a language switch and a '
        'new AI setup (#3911)', () async {
      // The l10n-dependent services are the real ones: each of them used to
      // rebuild the scheduler as well.
      final container = ProviderContainer(
        overrides: [
          studentIdProvider.overrideWith((ref) async => 'scheduler-student'),
          notificationServiceProvider
              .overrideWithValue(_SchedulerNotifications()),
          databaseProvider.overrideWithValue(_schedulerDatabase(0)),
        ],
      );
      addTearDown(container.dispose);
      await container.read(studentIdProvider.future);
      final scheduler = container.read(engagementSchedulerProvider);
      final mentor = scheduler.currentMentorService;

      container.read(l10nProvider.notifier).state = AppLocalizationsEs();
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('new-key');
      await Future<void>.delayed(Duration.zero);

      expect(container.read(engagementSchedulerProvider), same(scheduler));
      expect(scheduler.isDisposed, isFalse);
      expect(scheduler.currentMentorService, isNot(same(mentor)));
      expect(
        scheduler.currentMentorService,
        same(container.read(mentorServiceProvider('scheduler-student'))),
      );
    });

    test('behavioral: updateSettings toggle-off is honored by check-now',
        () async {
      final notifications = _SchedulerNotifications();
      final container = _makeSchedulerContainer(notifications);
      addTearDown(container.dispose);
      await container.read(studentIdProvider.future);
      final scheduler = container.read(engagementSchedulerProvider);

      await scheduler.updateSettings(
        SettingsBox(overworkAlertsEnabled: false),
      );
      final result = await scheduler.runDailyChecksNow();

      expect(result.isSuccess, isTrue);
      expect(notifications.hasShownAny, isFalse);
    });

    test('behavioral: check-now notifies when toggles are enabled', () async {
      final notifications = _SchedulerNotifications();
      final container = _makeSchedulerContainer(notifications);
      addTearDown(container.dispose);
      await container.read(studentIdProvider.future);
      final scheduler = container.read(engagementSchedulerProvider);

      await scheduler.updateSettings(SettingsBox());
      final result = await scheduler.runDailyChecksNow();

      expect(result.isSuccess, isTrue);
      expect(notifications.overworkHoursStudied, hasLength(1));
    });

    test('behavioral: settings changes propagate to the provider scheduler '
        'without a manual updateSettings (#2271)', () async {
      final notifications = _SchedulerNotifications();
      final container = _makeSchedulerContainer(
        notifications,
        settingsRepository: _FakeSettingsRepository(),
      );
      addTearDown(container.dispose);
      await container.read(studentIdProvider.future);
      await container.read(settingsProvider.notifier).loadSettings();
      final scheduler = container.read(engagementSchedulerProvider);

      // Default settings (overwork alerts on): the check notifies.
      final first = await scheduler.runDailyChecksNow();
      expect(first.isSuccess, isTrue);
      expect(notifications.overworkHoursStudied, hasLength(1));

      // Turning the toggle off through settingsProvider must reach the
      // provider-owned scheduler via its listener (#2271) — previously it
      // never received settings, so its gates always passed.
      await container.read(settingsProvider.notifier).updateSettings(
            const SettingsUpdate(overworkAlertsEnabled: false),
          );
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(settingsProvider).overworkAlertsEnabled,
        isFalse,
      );

      final second = await scheduler.runDailyChecksNow();
      expect(second.isSuccess, isTrue);
      expect(notifications.overworkHoursStudied, hasLength(1));
    });

    test('behavioral: nudge text resolves topic titles through the resolver',
        () async {
      final notifications = _SchedulerNotifications();
      final container = _makeSchedulerContainer(
        notifications,
        mastery: _SchedulerWeakTopicMastery(),
        topicRepository: _SchedulerTopicRepo(),
      );
      addTearDown(container.dispose);
      await container.read(studentIdProvider.future);
      final scheduler = container.read(engagementSchedulerProvider);

      await scheduler.updateSettings(SettingsBox());
      final result = await scheduler.runDailyChecksNow();

      expect(result.isSuccess, isTrue);
      expect(notifications.lowMasteryTopics, ['Algebra'],
          reason: 'the persisted id must be resolved for display');
    });

    test('behavioral: container disposal disposes the owned scheduler',
        () async {
      final notifications = _SchedulerNotifications();
      final container = _makeSchedulerContainer(notifications);
      await container.read(studentIdProvider.future);
      final scheduler = container.read(engagementSchedulerProvider);
      expect(scheduler.isDisposed, isFalse);

      container.dispose();

      expect(scheduler.isDisposed, isTrue);
    });

    test(
        'behavioral: proactive triggers resolve through the production wiring',
        () async {
      final notifications = _SchedulerNotifications();
      final spaced = _SchedulerSpacedRepetition(
        dueQuestions: [_schedulerQuestion('due-1')],
      );
      final container = _makeSchedulerContainer(notifications, spaced: spaced);
      addTearDown(container.dispose);
      await container.read(studentIdProvider.future);
      final scheduler = container.read(engagementSchedulerProvider);

      final result = await scheduler.evaluateProactiveTriggers();

      expect(result.isSuccess, isTrue);
      expect(
        result.data!.map((n) => n.nudgeType),
        contains('revision'),
        reason: 'the production provider must pass spacedRepetitionService '
            '(and the session/planner dependencies); otherwise the trigger '
            'resolver returns null and every proactive entry point silently '
            'degrades to a no-op',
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

      test('persists the selected LLM provider into settings state (#1545)',
          () async {
        final result = await controller.updateSettings(
          const SettingsUpdate(selectedModel: 'llama3'),
          llmProvider: LlmProvider.ollama,
        );
        expect(result.isSuccess, isTrue);
        expect(controller.currentState.llmProviderName, equals('ollama'),
            reason: 'startup restores the provider from this field');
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
        expect(controller.currentState.totalSessionCount, 10);
        expect(fakeRepo.currentSettings.totalSessionCount, 10);
      });

      test('updates study time', () async {
        await controller.updateStats(studyTimeMs: 3600000);
        expect(controller.currentState.totalStudyTimeMs, 3600000);
        expect(fakeRepo.currentSettings.totalStudyTimeMs, 3600000);
      });

      test('updates questions count', () async {
        await controller.updateStats(questions: 50);
        expect(controller.currentState.totalQuestions, 50);
        expect(fakeRepo.currentSettings.totalQuestions, 50);
      });

      test('does not change state when the repository fails', () async {
        fakeRepo.shouldThrow = true;
        await controller.updateStats(sessionCount: 10);
        expect(controller.currentState.totalSessionCount, 0);
      });
    });
  });
}

class _FakeSettingsRepository implements SettingsRepository {
  SettingsBox _settings = SettingsBox();
  bool shouldThrow = false;

  @override
  Result<({DateTime? date, String? path})> lastAutoBackup() =>
      Result.success((date: null, path: null));

  @override
  void attachBoxes({Box<dynamic>? settings, Box<dynamic>? profile}) {}
  @override
  Future<Result<void>> saveApiKeyBannerDismissal(
    String key,
    Object value,
  ) async =>
      Result.success(null);


  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<SettingsBox>> getSettings() async {
    if (shouldThrow) return Result.failure('storage error');
    return Result.success(_settings);
  }

  @override
  Future<Result<LlmProvider>> getProvider() async {
    if (shouldThrow) return Result.failure('provider read error');
    final provider = LlmProvider.tryParse(_settings.llmProviderName);
    if (provider == null) {
      return Result.failure(
        'Unknown stored LLM provider: ${_settings.llmProviderName}',
      );
    }
    return Result.success(provider);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async {
    if (shouldThrow) return Result.failure('provider save error');
    _settings = _settings.copyWith(llmProviderName: provider.name);
    return Result.success(null);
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
      llmProviderName: update.llmProviderName,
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
  Result<T> readAuxiliaryValue<T>(String key, {required T defaultValue}) =>
      Result.success(defaultValue);

  @override
  Future<Result<void>> saveAuxiliaryValue(String key, dynamic value) async =>
      Result.success(null);

  @override
  Future<Result<String?>> getApiKey({required String service}) async => Result.success(null);

  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async => Result.success(null);

  @override
  Future<Result<UserProfile?>> getProfileData() async => Result.success(null);

  @override
  Future<Result<UserProfile>> updateProfileLanguage(String language, {UserProfile? fallback}) async =>
      Result.success((fallback ?? UserProfile(id: 'default_profile', name: '')).copyWith(language: language));


  @override
  Future<Result<void>> migrateCredentials(Box<dynamic> box) async => Result.success(null);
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
    // Mirror the real repository: persist the stats into the settings box.
    _settings = _settings.copyWith(
      totalSessionCount: sessionCount,
      totalStudyTimeMs: studyTimeMs,
      totalQuestions: questions,
    );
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
  Future<Result<void>> ensureOpen() async => Result.success(null);

  @override
  Future<Result<void>> init() async => Result.success(null);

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
  Future<Result<void>> openBox(String boxName) async => Result.success(null);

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

/// Builds a container where every [engagementSchedulerProvider] dependency
/// is a hand-written fake, so the provider's single scheduler instance can
/// be exercised without Hive or platform plugins.
ProviderContainer _makeSchedulerContainer(
  _SchedulerNotifications notifications, {
  int todayMs = 10 * 3600 * 1000,
  MasteryGraphService? mastery,
  TopicRepository? topicRepository,
  SpacedRepetitionService? spaced,
  SettingsRepository? settingsRepository,
}) {
  const studentId = 'scheduler-student';
  return ProviderContainer(
    overrides: [
      if (settingsRepository != null)
        settingsRepositoryProvider.overrideWithValue(settingsRepository),
      studentIdProvider.overrideWith((ref) async => studentId),
      notificationServiceProvider.overrideWithValue(notifications),
      engagementNudgeRepoProvider.overrideWithValue(_SchedulerNudgeRepo()),
      engagementAdherenceRepoProvider
          .overrideWithValue(_SchedulerAdherenceRepo()),
      studyProgressTrackerProvider.overrideWithValue(_SchedulerTracker()),
      masteryGraphServiceProvider
          .overrideWithValue(mastery ?? _SchedulerMastery()),
      topicRepositoryProvider
          .overrideWithValue(topicRepository ?? TopicRepository()),
      planOrchestratorProvider.overrideWithValue(_SchedulerOrchestrator()),
      databaseProvider.overrideWithValue(_schedulerDatabase(todayMs)),
      engagementPlannerServiceProvider.overrideWithValue(_SchedulerPlanner()),
      mentorServiceProvider(studentId).overrideWithValue(_SchedulerMentor()),
      spacedRepetitionServiceProvider
          .overrideWithValue(spaced ?? _SchedulerSpacedRepetition()),
    ],
  );
}

DatabaseService _schedulerDatabase(int todayMs) {
  return DatabaseService(
    topicRepository: TopicRepository(),
    questionRepository: QuestionRepository(),
    attemptRepository: _FakeAttemptRepository(),
    lessonRepository: LessonRepository(),
    sessionRepository: _SchedulerSessionRepo(todayMs),
    subjectRepository: SubjectRepository(),
    conversationRepository: ConversationRepository(),
    tutorSessionRepository: TutorSessionRepository(),
  );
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

class _SchedulerTracker extends StudyProgressTracker {
  _SchedulerTracker()
      : super(
          attemptRepo: _FakeAttemptRepository(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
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

class _SchedulerMastery extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
      {String? subjectId}) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) async {
    return Result.success([]);
  }
}

Question _schedulerQuestion(String id) => Question(
      id: id,
      text: 'q $id',
      type: QuestionType.singleChoice,
      subjectId: 'math',
      topicId: 'topic-$id',
      createdAt: DateTime(2026, 3, 30),
      updatedAt: DateTime(2026, 3, 30),
    );

/// Spaced-repetition fake: lets a provider test observe whether the
/// production [engagementSchedulerProvider] construction actually reaches
/// the due-review source of the proactive triggers.
class _SchedulerSpacedRepetition extends SpacedRepetitionService {
  final List<Question> dueQuestions;

  _SchedulerSpacedRepetition({this.dueQuestions = const []})
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({
    DateTime? asOf,
  }) async {
    return Result.success(dueQuestions);
  }
}

/// Mastery fake with one weak topic, used to drive the display-name
/// resolution path from the scheduler provider.
class _SchedulerWeakTopicMastery extends _SchedulerMastery {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
      {String? subjectId}) async {
    return Result.success([
      MasteryState.initial(studentId: studentId, topicId: 'topic-1'),
    ]);
  }
}

/// Topic-repository fake mapping one id to a title for the resolver.
class _SchedulerTopicRepo extends TopicRepository {
  @override
  Future<Result<Topic?>> get(String key) async {
    if (key != 'topic-1') return Result.success(null);
    return Result.success(Topic(
      id: key,
      subjectId: 'subject-1',
      title: 'Algebra',
      description: '',
      syllabusText: '',
    ));
  }
}

class _SchedulerNudgeRepo extends EngagementNudgeRepository {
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
}

class _SchedulerAdherenceRepo extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(
      String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId,
      {double threshold = 0.5, Set<DateTime> restDays = const {}}) async {
    return Result.success(0);
  }

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async {
    return Result.success(1.0);
  }
}

class _SchedulerOrchestrator extends PlanAdherenceOrchestrator {
  _SchedulerOrchestrator()
      : super(adherenceRepository: _SchedulerAdherenceRepo());

  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    return Result.success(const AdherenceDeviation());
  }
}

class _SchedulerSessionRepo extends SessionRepository {
  final int todayMs;

  _SchedulerSessionRepo(this.todayMs);

  @override
  Future<Result<List<Session>>> getAll() async => Result.success([]);

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async =>
      Result.success([]);

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async =>
      Result.success(todayMs);
}

class _SchedulerPlanner extends PlannerService {
  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success([]);
  }
}

class _SchedulerLlm extends LlmService {
  _SchedulerLlm()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test',
          ),
        );
}

class _SchedulerMentor extends MentorService {
  _SchedulerMentor()
      : super(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: _FakeAttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: _SchedulerSessionRepo(0),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: _SchedulerLlm(),
          masteryService: _SchedulerMastery(),
          progressTracker: _SchedulerTracker(),
          modelId: 'test-model',
          studentId: 'scheduler-student',
          plannerService: _SchedulerPlanner(),
          nudgeRepo: _SchedulerNudgeRepo(),
          sessionRepository: _SchedulerSessionRepo(0),
          localeName: 'en',
        );

  @override
  Future<Result<List<WellbeingNudgeMessage>>> checkWellbeingAndGenerateNudges({
    bool Function(EngagementNudgeModel nudge)? isNudgeEnabled,
  }) async {
    return Result.success([]);
  }
}

class _SchedulerNotifications extends NotificationService {
  final List<double> overworkHoursStudied = [];
  final List<String> revisionTopicNames = [];
  final List<int> planAdjustmentLowDays = [];
  final List<({int id, String title, String body})> mentorMessages = [];
  final List<({int id, String body})> weeklyDigests = [];
  final List<String> lowMasteryTopics = [];
  int dailyReminders = 0;
  int cancellations = 0;

  bool get hasShownAny =>
      overworkHoursStudied.isNotEmpty ||
      revisionTopicNames.isNotEmpty ||
      planAdjustmentLowDays.isNotEmpty ||
      mentorMessages.isNotEmpty ||
      weeklyDigests.isNotEmpty ||
      lowMasteryTopics.isNotEmpty ||
      dailyReminders > 0;

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async =>
      Result.success(null);

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) async {
    dailyReminders++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    cancellations++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showOverworkWarning({
    required int id,
    required double hoursStudied,
  }) async {
    overworkHoursStudied.add(hoursStudied);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    String? topicId,
    required int daysSinceLastPractice,
  }) async {
    revisionTopicNames.add(topicName);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showPlanAdjustmentSuggestion({
    required int id,
    required int consecutiveLowDays,
  }) async {
    planAdjustmentLowDays.add(consecutiveLowDays);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showMentorMessage({
    required int id,
    required String title,
    required String body,
  }) async {
    mentorMessages.add((id: id, title: title, body: body));
    return Result.success(null);
  }

  @override
  Future<Result<void>> showWeeklyDigest({
    required int id,
    required String body,
  }) async {
    weeklyDigests.add((id: id, body: body));
    return Result.success(null);
  }

  @override
  Future<Result<void>> showLowMasteryWarning({
    required int id,
    required List<String> weakTopics,
  }) async {
    lowMasteryTopics.addAll(weakTopics);
    return Result.success(null);
  }
}
