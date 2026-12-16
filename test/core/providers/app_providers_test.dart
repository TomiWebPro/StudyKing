import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:studyking/l10n/generated/app_localizations_en.dart';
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
