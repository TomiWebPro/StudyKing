import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'settings_repository_test_helper.dart';

abstract class FakeSettingsRepository {
  Future<Result<void>> init();
  Future<Result<SettingsBox>> getSettings();
  Future<Result<void>> updateSettings(SettingsUpdate update);
  Future<Result<void>> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  });
  Future<Result<void>> saveApiKey({required String service, required String key});
  Future<Result<String?>> getApiKey({required String service});
  Future<Result<void>> saveProfileData(UserProfile profile);
  Future<Result<UserProfile?>> getProfileData();
  Future<Result<void>> clearSettings();
  Future<Result<void>> clearProfile();
  Future<Result<void>> saveProvider(LlmProvider provider);
  Future<Result<LlmProvider>> getProvider();
}

class InMemorySettingsRepository implements FakeSettingsRepository {
  final Map<String, dynamic> _settings = {};
  final Map<String, dynamic> _profile = {};
  bool _initialized = false;

  void _ensureInitialized() {
    if (!_initialized) {
      throw StateError('SettingsRepository not initialized');
    }
  }

  @override
  Future<Result<void>> init() async {
    _initialized = true;
    return Result.success(null);
  }

  @override
  Future<Result<SettingsBox>> getSettings() async {
    _ensureInitialized();
    return Result.success(SettingsBox(
      apiKey: '',
      apiBaseUrl: _settings['apiBaseUrl'] ?? 'https://openrouter.ai/api/v1',
      selectedModel: _settings['selectedModel'] ?? '',
      themeMode: _settings['themeMode'] ?? 0,
      fontSize: (_settings['fontSize'] as double?) ?? 16.0,
      totalSessionCount: _settings['totalSessionCount'] ?? 0,
      totalStudyTimeMs: _settings['totalStudyTimeMs'] ?? 0,
      totalQuestions: _settings['totalQuestions'] ?? 0,
      studyRemindersEnabled: _settings['studyRemindersEnabled'] ?? true,
      requestTimeoutSeconds: _settings['requestTimeoutSeconds'] ?? 120,
      sessionDurationMinutes: _settings['sessionDurationMinutes'] ?? 30,
      highContrastEnabled: _settings['highContrastEnabled'] ?? false,
      largeTouchTargets: _settings['largeTouchTargets'] ?? false,
      reduceMotion: _settings['reduceMotion'] ?? false,
      revisionRemindersEnabled: _settings['revisionRemindersEnabled'] ?? true,
      lessonNotificationsEnabled: _settings['lessonNotificationsEnabled'] ?? true,
      overworkAlertsEnabled: _settings['overworkAlertsEnabled'] ?? true,
      planAdjustmentNotificationsEnabled: _settings['planAdjustmentNotificationsEnabled'] ?? true,
    ));
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    _ensureInitialized();
    await getSettings();
    if (update.apiKey != null) _settings['apiKey'] = update.apiKey;
    if (update.apiBaseUrl != null) _settings['apiBaseUrl'] = update.apiBaseUrl;
    if (update.selectedModel != null) _settings['selectedModel'] = update.selectedModel;
    if (update.themeMode != null) _settings['themeMode'] = update.themeMode!.index;
    if (update.fontSize != null) _settings['fontSize'] = update.fontSize;
    if (update.studyRemindersEnabled != null) _settings['studyRemindersEnabled'] = update.studyRemindersEnabled;
    if (update.requestTimeoutSeconds != null) _settings['requestTimeoutSeconds'] = update.requestTimeoutSeconds;
    if (update.sessionDurationMinutes != null) _settings['sessionDurationMinutes'] = update.sessionDurationMinutes;
    if (update.highContrastEnabled != null) _settings['highContrastEnabled'] = update.highContrastEnabled;
    if (update.largeTouchTargets != null) _settings['largeTouchTargets'] = update.largeTouchTargets;
    if (update.reduceMotion != null) _settings['reduceMotion'] = update.reduceMotion;
    if (update.revisionRemindersEnabled != null) _settings['revisionRemindersEnabled'] = update.revisionRemindersEnabled;
    if (update.lessonNotificationsEnabled != null) _settings['lessonNotificationsEnabled'] = update.lessonNotificationsEnabled;
    if (update.overworkAlertsEnabled != null) _settings['overworkAlertsEnabled'] = update.overworkAlertsEnabled;
    if (update.planAdjustmentNotificationsEnabled != null) _settings['planAdjustmentNotificationsEnabled'] = update.planAdjustmentNotificationsEnabled;
    if (update.breakDurationSeconds != null) _settings['breakDurationSeconds'] = update.breakDurationSeconds;
    if (update.dailyReminderHour != null) _settings['dailyReminderHour'] = update.dailyReminderHour;
    if (update.dailyReminderMinute != null) _settings['dailyReminderMinute'] = update.dailyReminderMinute;
    if (update.firstFocusVisit != null) _settings['firstFocusVisit'] = update.firstFocusVisit;
    if (update.dailyReminderEnabled != null) _settings['dailyReminderEnabled'] = update.dailyReminderEnabled;
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  }) async {
    _ensureInitialized();
    final currentResult = await getSettings();
    final current = currentResult.data!;
    _settings['totalSessionCount'] = sessionCount ?? current.totalSessionCount;
    _settings['totalStudyTimeMs'] = studyTimeMs ?? current.totalStudyTimeMs;
    _settings['totalQuestions'] = questions ?? current.totalQuestions;
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveApiKey({
    required String service,
    required String key,
  }) async {
    _ensureInitialized();
    if (service == 'default') {
      _settings['apiKey'] = key;
    } else {
      _settings['apiKey_$service'] = key;
    }
    return Result.success(null);
  }

  @override
  Future<Result<String?>> getApiKey({required String service}) async {
    _ensureInitialized();
    if (service == 'default') {
      return Result.success(_settings['apiKey'] ?? '');
    } else {
      return Result.success(_settings['apiKey_$service']);
    }
  }

  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async {
    _ensureInitialized();
    _profile[profile.id] = profile;
    _profile['current_profile'] = profile.id;
    return Result.success(null);
  }

  @override
  Future<Result<UserProfile?>> getProfileData() async {
    _ensureInitialized();
    final currentId = _profile['current_profile'];
    if (currentId is String) {
      final profile = _profile[currentId];
      if (profile is UserProfile) return Result.success(profile);
    }

    if (_profile.isEmpty) {
      return Result.success(UserProfile(id: 'default_profile', name: ''));
    }

    for (final key in _profile.keys) {
      final value = _profile[key];
      if (value is UserProfile) {
        _profile['current_profile'] = value.id;
        return Result.success(value);
      }
    }

    return Result.success(null);
  }

  @override
  Future<Result<void>> clearSettings() async {
    _ensureInitialized();
    _settings.clear();
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearProfile() async {
    _ensureInitialized();
    _profile.clear();
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async {
    _ensureInitialized();
    _settings['llmProvider'] = provider.name;
    return Result.success(null);
  }

  @override
  Future<Result<LlmProvider>> getProvider() async {
    _ensureInitialized();
    final stored = _settings['llmProvider'] as String? ?? 'openRouter';
    final provider = LlmProvider.values.firstWhere(
      (p) => p.name == stored,
      orElse: () => LlmProvider.openRouter,
    );
    return Result.success(provider);
  }
}

void main() {
  sharedUninitializedTests();

  group('SettingsRepository construction', () {
    test('constructor creates new instances (singleton removed)', () {
      final a = SettingsRepository();
      final b = SettingsRepository();
      expect(identical(a, b), isFalse);
    });
  });

  group('InMemorySettingsRepository', () {
    late InMemorySettingsRepository repository;

    setUp(() async {
      repository = InMemorySettingsRepository();
      await repository.init();
    });

    sharedSettingsRepositoryTests(
      createInitialized: () => repository,
      createUninitialized: () => InMemorySettingsRepository(),
      label: 'InMemorySettingsRepository',
    );

    group('getProfileData edge cases', () {
      test('returns default profile when no profiles saved', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('default_profile'));
        expect(result.data!.name, equals(''));
        expect(result.data!.language, equals(''));
      });

      test('returns null when only non-profile keys exist', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        repo._profile['some_key'] = 'some_value';
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('finds profile by scanning when current_profile is not set', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        final profile = UserProfile(id: 'scanned', name: 'Found by scan');
        repo._profile['scanned'] = profile;
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('scanned'));
        expect(result.data!.name, equals('Found by scan'));
      });

      test('handles profile with non-String current_profile key', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        repo._profile['current_profile'] = 123;
        final profile = UserProfile(id: 'fallback', name: 'Fallback');
        repo._profile['fallback'] = profile;
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('fallback'));
      });

      test('returns null when box has keys but no UserProfile values', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        repo._profile['key1'] = 'string1';
        repo._profile['key2'] = 42;
        repo._profile['key3'] = true;
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('fallback profile when current_profile key has non-UserProfile value', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        repo._profile['current_profile'] = 'some_key';
        repo._profile['some_key'] = 'not a profile';
        final profile = UserProfile(id: 'scanned', name: 'Found by scan');
        repo._profile['scanned'] = profile;
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('scanned'));
      });

      test('fallback profile when current_profile key does not exist', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        repo._profile['current_profile'] = 'nonexistent_key';
        final profile = UserProfile(id: 'scanned', name: 'Fallback');
        repo._profile['scanned'] = profile;
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('scanned'));
      });
    });

    group('settings persistence across operations', () {
      test('preserves all settings after multiple updates', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.updateSettings(SettingsUpdate(apiKey: 'key1', fontSize: 18.0));
        await repo.updateSettings(SettingsUpdate(apiBaseUrl: 'https://url2.com', themeMode: ThemeMode.dark));
        await repo.updateSettings(SettingsUpdate(selectedModel: 'model3', studyRemindersEnabled: false));
        final settingsResult = await repo.getSettings();
        final settings = settingsResult.data!;
        expect(settings.apiKey, equals(''));
        expect((await repo.getApiKey(service: 'default')).data, equals('key1'));
        expect(settings.apiBaseUrl, equals('https://url2.com'));
        expect(settings.selectedModel, equals('model3'));
        expect(settings.themeMode, equals(ThemeMode.dark.index));
        expect(settings.fontSize, equals(18.0));
        expect(settings.studyRemindersEnabled, isFalse);
      });

      test('stats persist after updateSettings call', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.updateStats(sessionCount: 10, studyTimeMs: 5000, questions: 50);
        await repo.updateSettings(SettingsUpdate(fontSize: 20.0));
        final settingsResult = await repo.getSettings();
        final settings = settingsResult.data!;
        expect(settings.totalSessionCount, equals(10));
        expect(settings.totalStudyTimeMs, equals(5000));
        expect(settings.totalQuestions, equals(50));
        expect(settings.fontSize, equals(20.0));
      });
    });

    group('clear operations idempotency', () {
      test('clearProfile on already empty box does not throw', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.clearProfile();
        await repo.clearProfile();
        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
      });

      test('clearSettings on already empty box does not throw', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.clearSettings();
        await repo.clearSettings();
        final settingsResult = await repo.getSettings();
        final settings = settingsResult.data!;
        expect(settings.apiKey, equals(''));
        expect(settings.fontSize, equals(16.0));
      });
    });

    group('settings and profile box independence', () {
      test('clearing settings does not affect profile data', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.saveApiKey(service: 'default', key: 'sk-settings-key');
        await repo.saveProfileData(UserProfile(id: 'prof1', name: 'Profile User'));

        final settingsResult = await repo.getSettings();
        expect(settingsResult.data!.apiKey, equals(''));

        final profileResult = await repo.getProfileData();
        expect(profileResult.data!.name, equals('Profile User'));

        await repo.clearSettings();

        final settingsAfterClearResult = await repo.getSettings();
        expect(settingsAfterClearResult.data!.apiKey, equals(''));

        final profileAfterClearResult = await repo.getProfileData();
        expect(profileAfterClearResult.data!.name, equals('Profile User'));
      });

      test('clearing profile does not affect settings data', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.updateSettings(SettingsUpdate(apiKey: 'sk-profile-test', fontSize: 20.0));
        await repo.saveProfileData(UserProfile(id: 'prof2', name: 'Profile Two'));

        await repo.clearProfile();

        final settingsAfterClearResult = await repo.getSettings();
        expect(settingsAfterClearResult.data!.apiKey, equals(''));
        expect((await repo.getApiKey(service: 'default')).data, equals('sk-profile-test'));
        expect(settingsAfterClearResult.data!.fontSize, equals(20.0));

        final result = await repo.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('default_profile'));
      });
    });

    group('saveApiKey edge cases', () {
      test('saves and retrieves default key', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.saveApiKey(service: 'default', key: 'sk-default-only');
        expect((await repo.getApiKey(service: 'default')).data, equals('sk-default-only'));
        expect((await repo.getApiKey(service: 'other')).data, isNull);
      });

      test('custom service key does not overwrite default key', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.saveApiKey(service: 'default', key: 'sk-default');
        await repo.saveApiKey(service: 'custom', key: 'sk-custom');
        expect((await repo.getApiKey(service: 'default')).data, equals('sk-default'));
        expect((await repo.getApiKey(service: 'custom')).data, equals('sk-custom'));
      });

      test('empty string key can be saved', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.saveApiKey(service: 'default', key: '');
        expect((await repo.getApiKey(service: 'default')).data, equals(''));
      });
    });

    group('updateStats with nulls', () {
      test('updateStats with all null preserves existing values', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.updateStats(sessionCount: 10, studyTimeMs: 5000, questions: 50);
        await repo.updateStats();
        final settingsResult = await repo.getSettings();
        final settings = settingsResult.data!;
        expect(settings.totalSessionCount, equals(10));
        expect(settings.totalStudyTimeMs, equals(5000));
        expect(settings.totalQuestions, equals(50));
      });
    });

    group('saveProvider / getProvider edge cases', () {
      test('falls back to openRouter for unknown stored provider name', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        repo._settings['llmProvider'] = 'non_existent_provider';
        final providerResult = await repo.getProvider();
        expect(providerResult.data, LlmProvider.openRouter);
      });

      test('persists provider across multiple getProvider calls', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.saveProvider(LlmProvider.ollama);
        expect((await repo.getProvider()).data, LlmProvider.ollama);
        expect((await repo.getProvider()).data, LlmProvider.ollama);
      });
    });

    group('updateSettings with nulls', () {
      test('updateSettings with all null preserves existing values', () async {
        final repo = InMemorySettingsRepository();
        await repo.init();
        await repo.updateSettings(SettingsUpdate(
          apiKey: 'sk-existing',
          fontSize: 18.0,
          themeMode: ThemeMode.dark,
        ));
        await repo.updateSettings(SettingsUpdate());
        final settingsResult = await repo.getSettings();
        final settings = settingsResult.data!;
        expect(settings.apiKey, equals(''));
        expect((await repo.getApiKey(service: 'default')).data, equals('sk-existing'));
        expect(settings.fontSize, equals(18.0));
        expect(settings.themeMode, equals(ThemeMode.dark.index));
      });
    });

  });

  group('SettingsRepository (real Hive)', () {
    late SettingsRepository repository;
    late String hivePath;

    setUpAll(() {
      Hive.registerAdapter(SettingsBoxAdapter());
      Hive.registerAdapter(UserProfileAdapter());
      Hive.registerAdapter(AccessibilityPreferencesAdapter());
    });

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      hivePath = (await Directory.systemTemp.createTemp('settings_repo_test_')).path;
      Hive.init(hivePath);
      repository = SettingsRepository();
      await repository.init();
    });

    tearDown(() async {
      await Hive.close();
      await Directory(hivePath).delete(recursive: true);
    });

    // The same contract suite the fake group above runs, now against the
    // production Hive-backed repository, so fake/production drift fails here.
    sharedSettingsRepositoryTests(
      createInitialized: () => repository,
      createUninitialized: () => SettingsRepository(),
      label: 'SettingsRepository (real Hive)',
    );
  });
}
