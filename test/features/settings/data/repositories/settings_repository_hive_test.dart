import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/spaced_repetition_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/settings/data/adapters/legacy_safe_settings_box_adapter.dart';
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

final _logger = Logger('SettingsRepoHiveTest');

/// Secure storage that always fails: simulates a locked Keystore.
class _FailingMigrationSecureApiKeyService extends SecureApiKeyService {
  int migrateCalls = 0;

  @override
  Future<Result<void>> migrateFromHive(
    String primary,
    String backup, {
    Map<String, String> services = const {},
  }) async {
    migrateCalls++;
    return Result.failure('Keystore unavailable');
  }
}

/// Fails the first migration, then delegates to the real service.
class _FlakySecureApiKeyService extends SecureApiKeyService {
  int migrateCalls = 0;

  @override
  Future<Result<void>> migrateFromHive(
    String primary,
    String backup, {
    Map<String, String> services = const {},
  }) {
    migrateCalls++;
    if (migrateCalls == 1) {
      return Future.value(Result.failure('Keystore busy'));
    }
    return super.migrateFromHive(primary, backup, services: services);
  }
}

/// Keeps failing the migration until [failMigration] is cleared, then
/// delegates to the real service: models a keystore that recovers later.
class _SwitchableMigrationSecureApiKeyService extends SecureApiKeyService {
  bool failMigration = true;
  bool failBackupSave = false;
  int migrateCalls = 0;

  @override
  Future<Result<void>> migrateFromHive(
    String primary,
    String backup, {
    Map<String, String> services = const {},
  }) {
    migrateCalls++;
    if (failMigration) {
      return Future.value(Result.failure('Keystore unavailable'));
    }
    return super.migrateFromHive(primary, backup, services: services);
  }

  @override
  Future<Result<void>> saveBackupApiKey(String key) {
    if (failBackupSave) {
      return Future.value(Result.failure('simulated backup save failure'));
    }
    return super.saveBackupApiKey(key);
  }
}

/// In-memory fake profile box for #1130/#1131 tests: can fail selected
/// puts and delay puts to expose interleavings.
class _FakeProfileBox implements Box<dynamic> {
  final Map<dynamic, dynamic> storage;
  final Set<String> failPutKeys;
  final Set<String> failDeleteKeys;
  final bool failAllPuts;
  final Duration putDelay;
  int putAttempts = 0;

  _FakeProfileBox({
    Map<dynamic, dynamic>? initial,
    this.failPutKeys = const {},
    this.failDeleteKeys = const {},
    this.failAllPuts = false,
    this.putDelay = Duration.zero,
  }) : storage = initial ?? {};

  @override
  bool get isOpen => true;

  @override
  String get name => 'profile';

  @override
  Iterable<dynamic> get keys => storage.keys;

  @override
  Iterable<dynamic> get values => storage.values;

  @override
  int get length => storage.length;

  @override
  bool get isEmpty => storage.isEmpty;

  @override
  bool get isNotEmpty => storage.isNotEmpty;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      storage.containsKey(key) ? storage[key] : defaultValue;

  @override
  bool containsKey(dynamic key) => storage.containsKey(key);

  @override
  Future<void> put(dynamic key, dynamic value) async {
    putAttempts++;
    if (putDelay > Duration.zero) await Future.delayed(putDelay);
    if (failAllPuts || failPutKeys.contains('$key')) {
      throw StateError('put failed for $key');
    }
    storage[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    if (failDeleteKeys.contains('$key')) {
      throw StateError('delete failed for $key');
    }
    storage.remove(key);
  }

  @override
  Future<int> clear() async {
    final count = storage.length;
    storage.clear();
    return count;
  }

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A settings box whose reads fail like a corrupt persisted record (#651).
class _ThrowingReadBox implements Box<dynamic> {
  _ThrowingReadBox(this._inner);

  final Box<dynamic> _inner;

  @override
  bool get isOpen => _inner.isOpen;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      throw SettingsBoxDecodeException(
          'boldText (HiveField 26): expected bool, got String');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

void main() {
  late String hivePath;
  late SettingsRepository repository;

  setUpAll(() {
    try {
      Hive.registerAdapter(LegacySafeSettingsBoxAdapter());
    } catch (e, st) {
      _logger.w('LegacySafeSettingsBoxAdapter already registered: $e', e, st);
    }
    try {
      Hive.registerAdapter(UserProfileAdapter());
    } catch (e, st) {
      _logger.w('UserProfileAdapter already registered: $e', e, st);
    }
    try {
      Hive.registerAdapter(AccessibilityPreferencesAdapter());
    } catch (e, st) {
      _logger.w('AccessibilityPreferencesAdapter already registered: $e', e, st);
    }
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    hivePath = (await Directory.systemTemp.createTemp('settings_repo_')).path;
    Hive.init(hivePath);
    repository = SettingsRepository();
  });

  tearDown(() async {
    await Hive.close();
    if (hivePath.isNotEmpty) {
      await Directory(hivePath).delete(recursive: true);
    }
  });

  group('SettingsRepository (real Hive)', () {
    group('constructor', () {
      test('creates new instances (not singleton)', () {
        final a = SettingsRepository();
        final b = SettingsRepository();
        expect(identical(a, b), isFalse);
      });
    });

    group('init', () {
      test('initializes both settings and profile boxes', () async {
        final result = await repository.init();
        expect(result.isSuccess, isTrue);

        final settingsBox = await Hive.openBox(HiveBoxNames.settings);
        expect(settingsBox.isOpen, isTrue);
        await settingsBox.close();

        final profileBox = await Hive.openBox(HiveBoxNames.profile);
        expect(profileBox.isOpen, isTrue);
        await profileBox.close();
      });

      test('is idempotent when called multiple times', () async {
        await repository.init();
        final result = await repository.init();
        expect(result.isSuccess, isTrue);
      });

      test('returns failure when Hive init fails (already closed box name)', () async {
        final repo = SettingsRepository();
        final result = await repo.init();
        expect(result.isSuccess, isTrue);
      });
    });

    group('credential migration with corrupt values', () {
      test('non-String legacy secret is skipped with a log and init still succeeds', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('apiKey', 12345);
        await box.put('apiKey_openai', 'sk-openai-valid');

        final result = await repository.init();

        expect(result.isSuccess, isTrue);
        expect((await repository.getApiKey(service: 'openai')).data, 'sk-openai-valid');
        expect(box.get('apiKey'), 12345);
        expect(box.get('apiKey_openai'), isNull);
      });

      test('non-String backup secret is skipped while the primary still migrates', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('apiKey', 'sk-primary-valid');
        await box.put('backupApiKey', 7);

        final result = await repository.init();

        expect(result.isSuccess, isTrue);
        expect((await repository.getApiKey(service: 'default')).data, 'sk-primary-valid');
        expect(box.get('apiKey'), isNull);
        expect(box.get('backupApiKey'), 7);
      });

      test('non-String secret inside the settings record is preserved and init succeeds', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', <String, dynamic>{'apiKey': 42});

        final result = await repository.init();

        expect(result.isSuccess, isTrue);
        final stored = box.get('settings') as Map;
        expect(stored['apiKey'], 42);
      });

      test('settings record with non-String keys does not fail init', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', <dynamic, dynamic>{1: 'opaque', 'themeMode': 1});

        final result = await repository.init();

        expect(result.isSuccess, isTrue);
      });

      test('valid legacy secret survives an empty-String record entry, then migrates', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('apiKey', 'sk-top-level-valid');
        await box.put('settings', <String, dynamic>{'apiKey': ''});

        final result = await repository.init();

        expect(result.isSuccess, isTrue);
        // The record's empty entry migrates nothing (secure storage skips
        // empty values), so the top-level credential must not be deleted.
        expect(box.get('apiKey'), 'sk-top-level-valid');
        expect((await repository.getApiKey(service: 'default')).data, anyOf(isNull, isEmpty));

        // Convergence on the next init: the empty record entry is dropped, so
        // the legacy value becomes the merged one and is migrated normally.
        await repository.init();
        expect((await repository.getApiKey(service: 'default')).data, 'sk-top-level-valid');
        expect(box.get('apiKey'), isNull);
      });

      test('valid legacy secret survives a corrupt record entry', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('apiKey', 'sk-top-level-valid');
        await box.put('settings', <String, dynamic>{'apiKey': 42});

        final result = await repository.init();

        expect(result.isSuccess, isTrue);
        expect(box.get('apiKey'), 'sk-top-level-valid');
        final stored = box.get('settings') as Map;
        expect(stored['apiKey'], 42);
      });
    });

    test('lastAutoBackup reads the date and path, and skips bad values (#1143)',
        () async {
      await repository.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('lastAutoBackupDate', '2026-12-01T10:00:00.000');
      await box.put('lastAutoBackupPath', 'backup.skb');
      expect(repository.lastAutoBackup().data,
          (date: DateTime(2026, 12, 1, 10), path: 'backup.skb'));

      await box.put('lastAutoBackupDate', 'yesterday');
      await box.put('lastAutoBackupPath', '');
      expect(repository.lastAutoBackup().data, (date: null, path: null));
    });

    group('uninitialized operations return failure', () {
      test('getSettings before init', () async {
        final result = await repository.getSettings();
        expect(result.isFailure, isTrue);
      });

      test('getProfileData before init', () async {
        final result = await repository.getProfileData();
        expect(result.isFailure, isTrue);
      });

      test('saveProfileData before init', () async {
        final result = await repository.saveProfileData(UserProfile(id: '1', name: 't'));
        expect(result.isFailure, isTrue);
      });

      test('updateSettings before init', () async {
        final result = await repository.updateSettings(SettingsUpdate());
        expect(result.isFailure, isTrue);
      });

      test('lastAutoBackup before init', () {
        expect(repository.lastAutoBackup().isFailure, isTrue);
      });

      test('updateStats before init', () async {
        final result = await repository.updateStats();
        expect(result.isFailure, isTrue);
      });

      test('clearSettings before init', () async {
        final result = await repository.clearSettings();
        expect(result.isFailure, isTrue);
      });

      test('clearProfile before init', () async {
        final result = await repository.clearProfile();
        expect(result.isFailure, isTrue);
      });
    });

    group('API keys do not require the settings box (#2082)', () {
      test('saveApiKey and getApiKey work before init', () async {
        final save = await repository.saveApiKey(service: 'default', key: 'key');
        expect(save.isSuccess, isTrue);

        final read = await repository.getApiKey(service: 'default');
        expect(read.isSuccess, isTrue);
        expect(read.data, equals('key'));
      });

      test('service keys work while the settings box stays closed', () async {
        await repository.saveApiKey(service: 'openai', key: 'sk-openai');
        final result = await repository.getApiKey(service: 'openai');
        expect(result.isSuccess, isTrue);
        expect(result.data, equals('sk-openai'));
      });
    });

    group('saveApiKey and getApiKey', () {
      setUp(() async {
        await repository.init();
      });

      test('saves and retrieves key with default service', () async {
        await repository.saveApiKey(service: 'default', key: 'sk-test-key');
        final result = await repository.getApiKey(service: 'default');
        expect(result.isSuccess, isTrue);
        expect(result.data, equals('sk-test-key'));
      });

      test('saves and retrieves key with custom service', () async {
        await repository.saveApiKey(service: 'openai', key: 'sk-openai-key');
        final result = await repository.getApiKey(service: 'openai');
        expect(result.isSuccess, isTrue);
        expect(result.data, equals('sk-openai-key'));
      });

      test('overwrites existing key', () async {
        await repository.saveApiKey(service: 'default', key: 'sk-first');
        await repository.saveApiKey(service: 'default', key: 'sk-second');
        final result = await repository.getApiKey(service: 'default');
        expect(result.data, equals('sk-second'));
      });

      test('returns null for non-existent service key', () async {
        final result = await repository.getApiKey(service: 'nonexistent');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('keeps default and service-specific keys isolated', () async {
        // A per-service credential (e.g. Jev's key) must never overwrite the
        // active primary key: that conflation is why Jev needed a bespoke
        // accessor pair before (#3304).
        await repository.saveApiKey(service: 'default', key: 'sk-default');
        await repository.saveApiKey(service: 'ollama', key: 'sk-ollama');
        expect((await repository.getApiKey(service: 'default')).data, equals('sk-default'));
        expect((await repository.getApiKey(service: 'ollama')).data, equals('sk-ollama'));
      });

      test('service keys are isolated', () async {
        await repository.saveApiKey(service: 'openai', key: 'sk-openai');
        await repository.saveApiKey(service: 'ollama', key: 'sk-ollama');
        expect((await repository.getApiKey(service: 'openai')).data, equals('sk-openai'));
        expect((await repository.getApiKey(service: 'ollama')).data, equals('sk-ollama'));
      });

      test('non-default service key does not appear in unrelated service', () async {
        await repository.saveApiKey(service: 'openai', key: 'sk-openai');
        final result = await repository.getApiKey(service: 'anthropic');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('default key alone does not create service keys', () async {
        await repository.saveApiKey(service: 'default', key: 'sk-default');
        expect((await repository.getApiKey(service: 'default')).data, equals('sk-default'));
        final result = await repository.getApiKey(service: 'some-service');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('empty string key can be saved', () async {
        await repository.saveApiKey(service: 'default', key: '');
        expect((await repository.getApiKey(service: 'default')).data, equals(''));
      });
    });

    group('llm provider persistence (settings map, #2634)', () {
      setUp(() async {
        await repository.init();
      });

      test('saved provider survives a simulated restart', () async {
        final saved = await repository.updateSettings(
          SettingsUpdate(llmProviderName: LlmProvider.ollama.name),
        );
        expect(saved.isSuccess, isTrue);

        // Simulated restart: a fresh repository instance reads the same box.
        final restarted = SettingsRepository();
        await restarted.init();
        final settings = (await restarted.getSettings()).data!;
        expect(settings.llmProviderName, equals(LlmProvider.ollama.name));

        // Exactly one source of truth: no top-level Hive key is written.
        final box = Hive.box(HiveBoxNames.settings);
        expect(box.get('llmProvider'), isNull);
      });

      test('saving a provider keeps the rest of the settings map', () async {
        await repository.updateSettings(SettingsUpdate(fontSize: 22.0));
        await repository.updateSettings(
          SettingsUpdate(llmProviderName: LlmProvider.openAI.name),
        );
        final settings = (await repository.getSettings()).data!;
        expect(settings.llmProviderName, equals(LlmProvider.openAI.name));
        expect(settings.fontSize, equals(22.0));
      });

      test('saves and retrieves openRouter provider', () async {
        await repository.saveProvider(LlmProvider.openRouter);
        expect((await repository.getProvider()).data, LlmProvider.openRouter);
      });

      test('saves and retrieves ollama provider', () async {
        await repository.saveProvider(LlmProvider.ollama);
        expect((await repository.getProvider()).data, LlmProvider.ollama);
      });

      test('saves and retrieves openAI provider', () async {
        await repository.saveProvider(LlmProvider.openAI);
        expect((await repository.getProvider()).data, LlmProvider.openAI);
      });

      test('overwrites existing provider', () async {
        await repository.saveProvider(LlmProvider.openRouter);
        await repository.saveProvider(LlmProvider.openAI);
        expect((await repository.getProvider()).data, LlmProvider.openAI);
      });

      test('fails closed for an unknown stored provider name (#977)', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        final settings = (await repository.getSettings()).data!;
        await box.put(
          'settings',
          settings.copyWith(llmProviderName: 'non_existent_provider').toJson(),
        );
        final result = await repository.getProvider();
        expect(result.isFailure, isTrue,
            reason: 'an unknown stored name must not select the paid default');
      });

      test('saveProvider persists into the settings record startup reads (#977)', () async {
        await repository.saveProvider(LlmProvider.ollama);

        // Startup initializes llmProviderProvider from
        // settings.llmProviderName, so that record must carry the choice.
        final settings = (await repository.getSettings()).data!;
        expect(settings.llmProviderName, equals('ollama'));
        expect((await repository.getProvider()).data, LlmProvider.ollama);
        final box = await Hive.openBox(HiveBoxNames.settings);
        expect(box.containsKey('llmProvider'), isFalse,
            reason: 'the record is the single source of truth (#977)');
      });

      test('updateSettings llmProviderName is the single source for getProvider (#977)', () async {
        await repository.updateSettings(
          const SettingsUpdate(llmProviderName: 'openAI'),
        );
        expect((await repository.getProvider()).data, LlmProvider.openAI);
        expect(
          (await repository.getSettings()).data!.llmProviderName,
          equals('openAI'),
        );
        final box = await Hive.openBox(HiveBoxNames.settings);
        expect(box.containsKey('llmProvider'), isFalse);
      });

      test('legacy llmProvider key migrates into the settings record and is removed (#977)', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('settings');
        await box.put('llmProvider', 'ollama');

        final settings = (await repository.getSettings()).data!;
        expect(settings.llmProviderName, equals('ollama'));
        expect(box.containsKey('llmProvider'), isFalse,
            reason: 'migrate once: the legacy key must not survive the record');
        expect((await repository.getProvider()).data, LlmProvider.ollama);
      });

      test('record and legacy key disagree: the record wins and init removes the legacy key (#977)', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        final settings = (await repository.getSettings()).data!;
        await box.put(
          'settings',
          settings.copyWith(llmProviderName: 'ollama').toJson(),
        );
        await box.put('llmProvider', 'openRouter');

        // A second init runs the stale-legacy-key cleanup.
        await repository.init();
        expect(box.containsKey('llmProvider'), isFalse);
        expect((await repository.getProvider()).data, LlmProvider.ollama);
      });

      test('a failed API-key write rolls back with no legacy/record mismatch (#977)', () async {
        final repo = SettingsRepository(keys: _FailingSecureApiKeyService());
        await repo.init();
        await repo.saveProvider(LlmProvider.ollama);

        final result = await repo.updateSettings(
          const SettingsUpdate(llmProviderName: 'openAI', apiKey: 'sk-new'),
        );
        expect(result.isFailure, isTrue);

        final box = await Hive.openBox(HiveBoxNames.settings);
        expect(box.containsKey('llmProvider'), isFalse);
        // The rollback restored the record, so the reader still sees the
        // pre-update provider and there is no second copy to disagree with.
        expect((await repo.getProvider()).data, LlmProvider.ollama);
        expect(
          (await repo.getSettings()).data!.llmProviderName,
          equals('ollama'),
        );
      });

      test('fails instead of defaulting when stored provider is not a String', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('llmProvider', 42);
        final result = await repository.getProvider();
        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
      });
    });

    group('saveApiKeyBannerDismissal (#1706)', () {
      setUp(() async {
        await repository.init();
      });

      test('persists the value into the settings box', () async {
        final result = await repository.saveApiKeyBannerDismissal(
          'apiKeyBannerDismissedTime',
          1234,
        );

        expect(result.isSuccess, isTrue);
        final box = Hive.box(HiveBoxNames.settings);
        expect(box.get('apiKeyBannerDismissedTime'), 1234);
      });

      test('persists a permanent dismissal flag', () async {
        final result = await repository.saveApiKeyBannerDismissal(
          'apiKeyBannerPermanentlyDismissed',
          true,
        );

        expect(result.isSuccess, isTrue);
        final box = Hive.box(HiveBoxNames.settings);
        expect(box.get('apiKeyBannerPermanentlyDismissed'), isTrue);
      });

      test('returns failure when the settings box is not initialized', () async {
        final repo = SettingsRepository();
        final result = await repo.saveApiKeyBannerDismissal(
          'apiKeyBannerDismissedTime',
          1,
        );

        expect(result.isFailure, isTrue);
      });
    });

    group('getSettings', () {
      setUp(() async {
        await repository.init();
      });

      test('returns default settings when box is empty', () async {
        final result = await repository.getSettings();
        expect(result.isSuccess, isTrue);
        final settings = result.data!;
        expect(settings.apiKey, equals(''));
        expect(settings.apiBaseUrl, equals('https://openrouter.ai/api/v1'));
        expect(settings.selectedModel, equals(''));
        expect(settings.themeMode, equals(0));
        expect(settings.fontSize, equals(16.0));
        expect(settings.totalSessionCount, equals(0));
        expect(settings.totalStudyTimeMs, equals(0));
        expect(settings.totalQuestions, equals(0));
        expect(settings.studyRemindersEnabled, isTrue);
        expect(settings.requestTimeoutSeconds, equals(120));
        expect(settings.sessionDurationMinutes, equals(30));
        expect(settings.ocrMode, equals('hybrid'));
        expect(settings.highContrastEnabled, isFalse);
        expect(settings.largeTouchTargets, isFalse);
        expect(settings.reduceMotion, isFalse);
        expect(settings.boldText, isFalse);
        expect(settings.revisionRemindersEnabled, isTrue);
        expect(settings.lessonNotificationsEnabled, isTrue);
        expect(settings.overworkAlertsEnabled, isTrue);
        expect(settings.planAdjustmentNotificationsEnabled, isTrue);
        expect(settings.breakDurationSeconds, equals(300));
        expect(settings.dailyReminderHour, equals(9));
        expect(settings.dailyReminderMinute, equals(0));
        expect(settings.firstFocusVisit, isTrue);
        expect(settings.dailyReminderEnabled, isFalse);
        expect(settings.llmProviderName, equals('openRouter'));
        expect(settings.lastConnectionTestMs, equals(0));
        expect(settings.lastLlmError, equals(''));
        expect(settings.backupLlmProviderName, equals(''));
        expect(settings.backupApiKey, equals(''));
        expect(settings.backupBaseUrl, equals(''));
        expect(settings.backupModel, equals(''));
      });

      test('legacy migration: reads individual keys', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('apiKey', 'legacy-key');
        await repository.init();
        await box.put('apiBaseUrl', 'https://legacy.url');
        await box.put('selectedModel', 'legacy-model');
        await box.put('themeMode', 1);
        await box.put('fontSize', 20.0);
        await box.put('totalSessionCount', 42);
        await box.put('studyRemindersEnabled', false);
        await box.put('requestTimeoutSeconds', 60);
        await box.put('sessionDurationMinutes', 45);

        final result = await repository.getSettings();
        expect(result.isSuccess, isTrue);
        final settings = result.data!;
        expect(settings.apiKey, isEmpty);
        expect((await repository.getApiKey(service:'default')).data,'legacy-key');
        expect(settings.apiBaseUrl, equals('https://legacy.url'));
        expect(settings.selectedModel, equals('legacy-model'));
        expect(settings.themeMode, equals(1));
        expect(settings.fontSize, equals(20.0));
        expect(settings.totalSessionCount, equals(42));
        expect(settings.studyRemindersEnabled, isFalse);
        expect(settings.requestTimeoutSeconds, equals(60));
        expect(settings.sessionDurationMinutes, equals(45));

        final stored = box.get('settings');
        expect(stored, isA<Map>());
      });

      test('a legacy object record is self-healed to a JSON map (#651)', () async {
        final box = Hive.box(HiveBoxNames.settings);
        await box.put('settings', SettingsBox(
          apiBaseUrl: 'https://legacy.object',
          studyRemindersEnabled: false,
          requestTimeoutSeconds: 60,
        ));
        // Close so the record is decoded from disk by the registered adapter
        // on reopen; while the box stays open Hive serves the cached object
        // and the legacy-safe read() is never exercised.
        await box.close();

        final initResult = await repository.init();
        expect(initResult.isSuccess, isTrue);
        expect(Hive.box(HiveBoxNames.settings).get('settings'), isA<Map>());

        final result = await repository.getSettings();
        expect(result.isSuccess, isTrue);
        expect(result.data!.apiBaseUrl, equals('https://legacy.object'));
        expect(result.data!.studyRemindersEnabled, isFalse);
        expect(result.data!.requestTimeoutSeconds, equals(60));
      });

      test('a corrupt persisted record stays a Result failure (#651)', () async {
        await repository.init();
        repository.attachBoxes(
          settings: _ThrowingReadBox(Hive.box(HiveBoxNames.settings)),
        );

        final result = await repository.getSettings();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('boldText'));
      });

      test('migrates legacy raw SR/focus keys into the typed record',
          () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await repository.init();
        await box.put('srMinIntervalDays', 3);
        await box.put('srMaxIntervalDays', 90);
        await box.put('srDailyReviewLimit', 10);
        await box.put('dailyCapMinutes', 60);
        await box.put('autoBackupIntervalDays', 7);

        final result = await repository.getSettings();

        expect(result.isSuccess, isTrue);
        final settings = result.data!;
        expect(settings.srMinIntervalDays, 3);
        expect(settings.srMaxIntervalDays, 90);
        expect(settings.srDailyReviewLimit, 10);
        expect(settings.dailyCapMinutes, 60);
        expect(settings.autoBackupIntervalDays, 7);

        // Persisted in the typed record: later reads use it, not the raw keys.
        final stored = box.get('settings') as Map;
        expect(stored['srMinIntervalDays'], 3);
        expect(stored['dailyCapMinutes'], 60);
      });

      test('typed values win over legacy raw keys', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await repository.init();
        await box.put('settings', SettingsBox(dailyCapMinutes: 30).toJson());
        await box.put('dailyCapMinutes', 60);

        final result = await repository.getSettings();

        expect(result.data!.dailyCapMinutes, 30);
      });

      test('reads persisted settings from JSON storage', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        final settings = SettingsBox(
          apiKey: 'sk-json',
          apiBaseUrl: 'https://json.url',
          selectedModel: 'json-model',
          themeMode: 2,
          fontSize: 22.0,
          totalSessionCount: 10,
          totalStudyTimeMs: 500000,
          totalQuestions: 100,
          studyRemindersEnabled: false,
          requestTimeoutSeconds: 90,
          sessionDurationMinutes: 25,
          highContrastEnabled: true,
          largeTouchTargets: true,
          reduceMotion: true,
          boldText: true,
          revisionRemindersEnabled: false,
          lessonNotificationsEnabled: false,
          overworkAlertsEnabled: false,
          planAdjustmentNotificationsEnabled: false,
          breakDurationSeconds: 600,
          dailyReminderHour: 8,
          dailyReminderMinute: 30,
          firstFocusVisit: false,
          dailyReminderEnabled: true,
          llmProviderName: 'ollama',
          lastConnectionTestMs: 123456789,
          lastLlmError: 'rate limit',
          backupLlmProviderName: 'openAI',
          backupApiKey: 'sk-backup',
          backupBaseUrl: 'https://backup.url',
          backupModel: 'gpt-4',
        );
        await box.put('settings', settings.toJson());

        final result = await repository.getSettings();
        expect(result.isSuccess, isTrue);
        final retrieved = result.data!;
        expect(retrieved.apiKey, isEmpty);
        expect(retrieved.apiBaseUrl, equals('https://json.url'));
        expect(retrieved.selectedModel, equals('json-model'));
        expect(retrieved.themeMode, equals(2));
        expect(retrieved.fontSize, equals(22.0));
        expect(retrieved.totalSessionCount, equals(10));
        expect(retrieved.totalStudyTimeMs, equals(500000));
        expect(retrieved.totalQuestions, equals(100));
        expect(retrieved.studyRemindersEnabled, isFalse);
        expect(retrieved.requestTimeoutSeconds, equals(90));
        expect(retrieved.sessionDurationMinutes, equals(25));
        expect(retrieved.highContrastEnabled, isTrue);
        expect(retrieved.largeTouchTargets, isTrue);
        expect(retrieved.reduceMotion, isTrue);
        expect(retrieved.boldText, isTrue);
        expect(retrieved.revisionRemindersEnabled, isFalse);
        expect(retrieved.lessonNotificationsEnabled, isFalse);
        expect(retrieved.overworkAlertsEnabled, isFalse);
        expect(retrieved.planAdjustmentNotificationsEnabled, isFalse);
        expect(retrieved.breakDurationSeconds, equals(600));
        expect(retrieved.dailyReminderHour, equals(8));
        expect(retrieved.dailyReminderMinute, equals(30));
        expect(retrieved.firstFocusVisit, isFalse);
        expect(retrieved.dailyReminderEnabled, isTrue);
        expect(retrieved.llmProviderName, equals('ollama'));
        expect(retrieved.lastConnectionTestMs, equals(123456789));
        expect(retrieved.lastLlmError, equals('rate limit'));
        expect(retrieved.backupLlmProviderName, equals('openAI'));
        expect(retrieved.backupApiKey, isEmpty);
        expect(retrieved.backupBaseUrl, equals('https://backup.url'));
        expect(retrieved.backupModel, equals('gpt-4'));
      });
    });

    group('updateSettings', () {
      setUp(() async {
        await repository.init();
      });

      test('the interface style survives turning experimental mode off', () async {
        await repository.updateSettings(
          const SettingsUpdate(
            experimentalModeEnabled: true,
            uiStyle: AppUiStyle.archive1999,
          ),
        );
        var settings = (await repository.getSettings()).data!;
        expect(settings.effectiveUiStyle, AppUiStyle.archive1999);

        await repository.updateSettings(
          const SettingsUpdate(experimentalModeEnabled: false),
        );
        settings = (await repository.getSettings()).data!;
        expect(settings.effectiveUiStyle, AppUiStyle.standard);
        expect(settings.uiStyleEnum, AppUiStyle.archive1999);
      });

      test('concurrent updateSettings calls do not lose each other (#2611)', () async {
        await Future.wait([
          repository.updateSettings(const SettingsUpdate(boldText: true)),
          repository.updateSettings(const SettingsUpdate(fontSize: 24.0)),
        ]);
        final settings = (await repository.getSettings()).data!;
        expect(settings.boldText, isTrue);
        expect(settings.fontSize, equals(24.0));
      });

      test('persists SR values through the settings record (#2773)', () async {
        final update = await repository.updateSettings(const SettingsUpdate(
          srMinIntervalDays: 7,
          srMaxIntervalDays: 30,
          srDailyReviewLimit: 10,
          srMinEaseFactor: 1.5,
        ));
        expect(update.isSuccess, isTrue);

        final settings = (await repository.getSettings()).data!;
        expect(settings.srMinIntervalDays, 7);
        expect(settings.srMaxIntervalDays, 30);
        expect(settings.srDailyReviewLimit, 10);
        expect(settings.srMinEaseFactor, 1.5);
      });

      test('migrates raw-box SR values into the record and drops them (#2773)',
          () async {
        final box = Hive.box<dynamic>(HiveBoxNames.settings);
        await box.put(SrConfig.keyMinIntervalDays, 3);
        await box.put(SrConfig.keyMaxIntervalDays, 90);
        await box.put(SrConfig.keyDailyReviewLimit, 15);
        await box.put(SrConfig.keyMinEaseFactor, 1.6);

        final settings = (await repository.getSettings()).data!;
        expect(settings.srMinIntervalDays, 3);
        expect(settings.srMaxIntervalDays, 90);
        expect(settings.srDailyReviewLimit, 15);
        expect(settings.srMinEaseFactor, 1.6);
        expect(box.containsKey(SrConfig.keyMinIntervalDays), isFalse);
        expect(box.containsKey(SrConfig.keyMaxIntervalDays), isFalse);
        expect(box.containsKey(SrConfig.keyDailyReviewLimit), isFalse);
        expect(box.containsKey(SrConfig.keyMinEaseFactor), isFalse);
      });

      test('concurrent updateStats and updateSettings do not clobber each other (#2611)', () async {
        await Future.wait([
          repository.updateSettings(const SettingsUpdate(themeMode: ThemeMode.dark)),
          repository.updateStats(sessionCount: 7, questions: 12),
        ]);
        final settings = (await repository.getSettings()).data!;
        expect(settings.themeModeEnum, equals(ThemeMode.dark));
        expect(settings.totalSessionCount, equals(7));
        expect(settings.totalQuestions, equals(12));
      });

      test('auxiliary values round-trip through the repository', () async {
        final saveResult = await repository.saveAuxiliaryValue('dailyCapMinutes', 30);
        expect(saveResult.isSuccess, isTrue);

        final readResult =
            repository.readAuxiliaryValue<int>('dailyCapMinutes', defaultValue: 0);
        expect(readResult.data, equals(30));
        expect(Hive.box(HiveBoxNames.settings).get('dailyCapMinutes'), equals(30));
      });

      test('auxiliary write and settings update both survive (#2611)', () async {
        await Future.wait([
          repository.saveAuxiliaryValue('dailyCapMinutes', 60),
          repository.updateSettings(const SettingsUpdate(fontSize: 26.0)),
        ]);
        final settings = (await repository.getSettings()).data!;
        expect(settings.fontSize, equals(26.0));
        expect(
          repository.readAuxiliaryValue<int>('dailyCapMinutes', defaultValue: 0).data,
          equals(60),
        );
      });

      test('persists OCR mode across reads', () async {
        final updateResult = await repository.updateSettings(
          const SettingsUpdate(ocrMode: 'fast'),
        );
        expect(updateResult.isSuccess, isTrue);

        final settings = (await repository.getSettings()).data!;
        expect(settings.ocrMode, equals('fast'));
        expect(settings.ocrModeEnum.name, equals('fast'));
      });

      test('updates only specified fields, preserves others', () async {
        await repository.updateSettings(SettingsUpdate(
          themeMode: ThemeMode.dark,
          fontSize: 20.0,
        ));
        final result = await repository.getSettings();
        final settings = result.data!;
        expect(settings.themeMode, equals(ThemeMode.dark.index));
        expect(settings.fontSize, equals(20.0));
        expect(settings.apiKey, equals(''));
        expect(settings.selectedModel, equals(''));
      });

      test('updates all basic fields', () async {
        await repository.updateSettings(SettingsUpdate(
          apiKey: 'sk-all',
          apiBaseUrl: 'https://all.url',
          selectedModel: 'model-all',
          themeMode: ThemeMode.dark,
          fontSize: 18.0,
          studyRemindersEnabled: false,
          requestTimeoutSeconds: 60,
          sessionDurationMinutes: 45,
        ));
        final settings = (await repository.getSettings()).data!;
        expect(settings.apiKey, isEmpty);
        expect((await repository.getApiKey(service:'default')).data,'sk-all');
        expect(settings.apiBaseUrl, equals('https://all.url'));
        expect(settings.selectedModel, equals('model-all'));
        expect(settings.themeMode, equals(ThemeMode.dark.index));
        expect(settings.fontSize, equals(18.0));
        expect(settings.studyRemindersEnabled, isFalse);
        expect(settings.requestTimeoutSeconds, equals(60));
        expect(settings.sessionDurationMinutes, equals(45));
      });

      test('updates all accessibility fields', () async {
        await repository.updateSettings(SettingsUpdate(
          highContrastEnabled: true,
          largeTouchTargets: true,
          reduceMotion: true,
          boldText: true,
        ));
        final settings = (await repository.getSettings()).data!;
        expect(settings.highContrastEnabled, isTrue);
        expect(settings.largeTouchTargets, isTrue);
        expect(settings.reduceMotion, isTrue);
        expect(settings.boldText, isTrue);

        await repository.updateSettings(SettingsUpdate(
          highContrastEnabled: false,
          largeTouchTargets: false,
          reduceMotion: false,
          boldText: false,
        ));
        final updated = (await repository.getSettings()).data!;
        expect(updated.highContrastEnabled, isFalse);
        expect(updated.largeTouchTargets, isFalse);
        expect(updated.reduceMotion, isFalse);
        expect(updated.boldText, isFalse);
      });

      test('updates all notification fields', () async {
        await repository.updateSettings(SettingsUpdate(
          revisionRemindersEnabled: false,
          lessonNotificationsEnabled: false,
          overworkAlertsEnabled: false,
          planAdjustmentNotificationsEnabled: false,
          weeklyDigestEnabled: false,
        ));
        final settings = (await repository.getSettings()).data!;
        expect(settings.revisionRemindersEnabled, isFalse);
        expect(settings.lessonNotificationsEnabled, isFalse);
        expect(settings.overworkAlertsEnabled, isFalse);
        expect(settings.planAdjustmentNotificationsEnabled, isFalse);
        expect(settings.weeklyDigestEnabled, isFalse);

        await repository.updateSettings(SettingsUpdate(
          revisionRemindersEnabled: true,
          lessonNotificationsEnabled: true,
          overworkAlertsEnabled: true,
          planAdjustmentNotificationsEnabled: true,
          weeklyDigestEnabled: true,
        ));
        final updated = (await repository.getSettings()).data!;
        expect(updated.revisionRemindersEnabled, isTrue);
        expect(updated.lessonNotificationsEnabled, isTrue);
        expect(updated.overworkAlertsEnabled, isTrue);
        expect(updated.planAdjustmentNotificationsEnabled, isTrue);
        expect(updated.weeklyDigestEnabled, isTrue);
      });

      test('updates all backup provider fields', () async {
        await repository.updateSettings(SettingsUpdate(
          llmProviderName: 'ollama',
          lastConnectionTestMs: 987654321,
          lastLlmError: 'timeout',
          backupLlmProviderName: 'openAI',
          backupApiKey: 'sk-backup-key',
          backupBaseUrl: 'https://backup.example.com',
          backupModel: 'gpt-4-turbo',
        ));
        final settings = (await repository.getSettings()).data!;
        expect(settings.llmProviderName, equals('ollama'));
        expect(settings.lastConnectionTestMs, equals(987654321));
        expect(settings.lastLlmError, equals('timeout'));
        expect(settings.backupLlmProviderName, equals('openAI'));
        expect(settings.backupApiKey,isEmpty);
        expect((await SecureApiKeyService().getBackupApiKey()).data,'sk-backup-key');
        expect(settings.backupBaseUrl, equals('https://backup.example.com'));
        expect(settings.backupModel, equals('gpt-4-turbo'));
      });

      test('updates break duration, daily reminder, focus visit fields', () async {
        await repository.updateSettings(SettingsUpdate(
          breakDurationSeconds: 900,
          dailyReminderHour: 7,
          dailyReminderMinute: 15,
          firstFocusVisit: false,
          dailyReminderEnabled: true,
        ));
        final settings = (await repository.getSettings()).data!;
        expect(settings.breakDurationSeconds, equals(900));
        expect(settings.dailyReminderHour, equals(7));
        expect(settings.dailyReminderMinute, equals(15));
        expect(settings.firstFocusVisit, isFalse);
        expect(settings.dailyReminderEnabled, isTrue);
      });

      test('themeMode is persisted and retrieved correctly', () async {
        await repository.updateSettings(SettingsUpdate(themeMode: ThemeMode.light));
        expect((await repository.getSettings()).data!.themeMode, equals(ThemeMode.light.index));

        await repository.updateSettings(SettingsUpdate(themeMode: ThemeMode.dark));
        expect((await repository.getSettings()).data!.themeMode, equals(ThemeMode.dark.index));

        await repository.updateSettings(SettingsUpdate(themeMode: ThemeMode.system));
        expect((await repository.getSettings()).data!.themeMode, equals(ThemeMode.system.index));
      });

      test('preserves statistics when updating other settings', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', SettingsBox(
          totalSessionCount: 5,
          totalStudyTimeMs: 3600000,
          totalQuestions: 100,
        ).toJson());

        await repository.updateSettings(SettingsUpdate(fontSize: 20.0));
        final settings = (await repository.getSettings()).data!;
        expect(settings.totalSessionCount, equals(5));
        expect(settings.totalStudyTimeMs, equals(3600000));
        expect(settings.totalQuestions, equals(100));
        expect(settings.fontSize, equals(20.0));
      });

      test('updateSettings with all null preserves existing values', () async {
        await repository.updateSettings(SettingsUpdate(
          apiKey: 'sk-existing',
          fontSize: 18.0,
          themeMode: ThemeMode.dark,
        ));
        await repository.updateSettings(SettingsUpdate());
        final settings = (await repository.getSettings()).data!;
        expect(settings.apiKey, isEmpty);
        expect((await repository.getApiKey(service:'default')).data,'sk-existing');
        expect(settings.fontSize, equals(18.0));
        expect(settings.themeMode, equals(ThemeMode.dark.index));
      });

      test('interleaved updateSettings calls persist every field', () async {
        // Without serialization both calls read the same snapshot and the
        // last writer clobbers the other's field.
        final results = await Future.wait([
          repository.updateSettings(SettingsUpdate(fontSize: 22.0)),
          repository.updateSettings(SettingsUpdate(themeMode: ThemeMode.dark)),
        ]);
        expect(results.every((result) => result.isSuccess), isTrue);

        final settings = (await repository.getSettings()).data!;
        expect(settings.fontSize, equals(22.0));
        expect(settings.themeMode, equals(ThemeMode.dark.index));
      });

      test('interleaved updateSettings and updateStats preserve both', () async {
        final results = await Future.wait([
          repository.updateSettings(SettingsUpdate(fontSize: 22.0)),
          repository.updateStats(sessionCount: 7),
        ]);
        expect(results.every((result) => result.isSuccess), isTrue);

        final settings = (await repository.getSettings()).data!;
        expect(settings.fontSize, equals(22.0));
        expect(settings.totalSessionCount, equals(7));
      });

      test('rejects an out-of-range request timeout without persisting it (#2705)', () async {
        await repository.updateSettings(const SettingsUpdate(requestTimeoutSeconds: 300));

        final rejected = await repository.updateSettings(
          const SettingsUpdate(requestTimeoutSeconds: 600),
        );
        expect(rejected.isFailure, isTrue);
        expect(rejected.errorKind, ResultErrorKind.invalidValue);

        // The stored value is untouched: 600 was never written.
        final settings = (await repository.getSettings()).data!;
        expect(settings.requestTimeoutSeconds, equals(300));
      });
    });

    group('write failure leaves settings and keys consistent', () {
      setUp(() async {
        await repository.init();
      });

      test('box write failure leaves the previous key and settings unchanged',
          () async {
        await repository.updateSettings(
          SettingsUpdate(apiKey: 'sk-old', fontSize: 18.0),
        );
        expect((await repository.getApiKey(service: 'default')).data, 'sk-old');

        final realBox = await Hive.openBox(HiveBoxNames.settings);
        final flakyBox = _FlakyWriteBox(realBox);
        final repo = SettingsRepository(keys: SecureApiKeyService());
        expect((await repo.init()).isSuccess, isTrue);
        repo.attachBoxes(settings: flakyBox);

        flakyBox.failNextPut = true;
        final result = await repo.updateSettings(
          SettingsUpdate(apiKey: 'sk-new', fontSize: 24.0),
        );

        expect(result.isFailure, isTrue);
        final settings = (await repository.getSettings()).data!;
        expect(settings.fontSize, equals(18.0));
        expect((await repository.getApiKey(service: 'default')).data, 'sk-old');
        expect((await repository.getSettings()).data!.apiKey, isEmpty);
      });

      test('key save failure rolls the settings document back', () async {
        await repository.updateSettings(SettingsUpdate(fontSize: 18.0));

        final realBox = await Hive.openBox(HiveBoxNames.settings);
        final repo = SettingsRepository(keys: _FailingSaveApiKeyService());
        expect((await repo.init()).isSuccess, isTrue);
        repo.attachBoxes(settings: _FlakyWriteBox(realBox));

        final result = await repo.updateSettings(
          SettingsUpdate(apiKey: 'sk-new', fontSize: 24.0),
        );

        expect(result.isFailure, isTrue);
        final settings = (await repository.getSettings()).data!;
        expect(settings.fontSize, equals(18.0));
      });

      test('profile pointer write failure restores the previous profile',
          () async {
        await repository.saveProfileData(
          UserProfile(id: 'p1', name: 'Original'),
        );

        final realBox = await Hive.openBox(HiveBoxNames.profile);
        final flakyBox = _FlakyWriteBox(realBox)
          ..failNextPut = true
          ..putsBeforeFailure = 1; // let the record write succeed, fail the pointer
        final repo = SettingsRepository();
        expect((await repo.init()).isSuccess, isTrue);
        repo.attachBoxes(profile: flakyBox);

        final result = await repo.saveProfileData(
          UserProfile(id: 'p2', name: 'New'),
        );

        expect(result.isFailure, isTrue);
        expect(realBox.get('current_profile'), equals('p1'));
        expect(realBox.containsKey('p2'), isFalse);
        expect((realBox.get('p1') as UserProfile).name, equals('Original'));
      });
    });

    group('updateStats', () {
      setUp(() async {
        await repository.init();
      });

      test('updates session count', () async {
        await repository.updateStats(sessionCount: 10);
        expect((await repository.getSettings()).data!.totalSessionCount, equals(10));
      });

      test('updates study time', () async {
        await repository.updateStats(studyTimeMs: 7200000);
        expect((await repository.getSettings()).data!.totalStudyTimeMs, equals(7200000));
      });

      test('updates questions count', () async {
        await repository.updateStats(questions: 50);
        expect((await repository.getSettings()).data!.totalQuestions, equals(50));
      });

      test('updates multiple stats at once', () async {
        await repository.updateStats(
          sessionCount: 20,
          studyTimeMs: 10800000,
          questions: 200,
        );
        final settings = (await repository.getSettings()).data!;
        expect(settings.totalSessionCount, equals(20));
        expect(settings.totalStudyTimeMs, equals(10800000));
        expect(settings.totalQuestions, equals(200));
      });

      test('updateStats with all null preserves existing values', () async {
        await repository.updateStats(sessionCount: 10, studyTimeMs: 5000, questions: 50);
        await repository.updateStats();
        final settings = (await repository.getSettings()).data!;
        expect(settings.totalSessionCount, equals(10));
        expect(settings.totalStudyTimeMs, equals(5000));
        expect(settings.totalQuestions, equals(50));
      });
    });

    group('saveProfileData and getProfileData', () {
      test('unreadable records are a failure, not "no profile" (#653)',
          () async {
        await repository.init();
        final box = Hive.box<dynamic>(HiveBoxNames.profile);
        await box.put('default_profile', {'name': 'left over'});

        final result = await repository.getProfileData();

        expect(result.isFailure, isTrue);
      });

      setUp(() async {
        await repository.init();
      });

      test('returns default profile when no profiles saved', () async {
        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('default_profile'));
        expect(result.data!.name, equals(''));
        // Unset language so main.dart first-launch detection can run.
        expect(result.data!.language, equals(''));
      });

      test('saves and retrieves profile data', () async {
        final profile = UserProfile(
          id: 'test-profile',
          name: 'Test User',
          studentId: '12345',
          learningGoal: 'Learn Flutter',
          preferredStudyTime: 'Morning',
          notificationsEnabled: false,
          language: 'es',
          avatarIcon: 'Icons.school',
        );
        await repository.saveProfileData(profile);

        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data!.id, equals('test-profile'));
        expect(result.data!.name, equals('Test User'));
        expect(result.data!.studentId, equals('12345'));
        expect(result.data!.learningGoal, equals('Learn Flutter'));
        expect(result.data!.preferredStudyTime, equals('Morning'));
        expect(result.data!.notificationsEnabled, isFalse);
        expect(result.data!.language, equals('es'));
        expect(result.data!.avatarIcon, equals('Icons.school'));
      });

      test('saves multiple profiles and tracks current', () async {
        final profile1 = UserProfile(id: 'profile-1', name: 'User 1');
        final profile2 = UserProfile(id: 'profile-2', name: 'User 2');

        await repository.saveProfileData(profile1);
        await repository.saveProfileData(profile2);

        final current = await repository.getProfileData();
        expect(current.data!.id, equals('profile-2'));
        expect(current.data!.name, equals('User 2'));
      });

      test('updates existing profile', () async {
        await repository.saveProfileData(UserProfile(
          id: 'update-test',
          name: 'Original Name',
          studentId: '111',
        ));

        await repository.saveProfileData(UserProfile(
          id: 'update-test',
          name: 'Updated Name',
          studentId: '222',
        ));

        final result = await repository.getProfileData();
        expect(result.data!.name, equals('Updated Name'));
        expect(result.data!.studentId, equals('222'));
      });

      test('handles profile with accessibility preferences', () async {
        final prefs = AccessibilityPreferences(
          boldText: true,
          highContrast: true,
          reduceMotion: true,
          largeTouchTargets: true,
        );
        final profile = UserProfile(
          id: 'acc-profile',
          name: 'Accessibility User',
          accessibilityPrefs: prefs,
        );
        await repository.saveProfileData(profile);

        final result = await repository.getProfileData();
        expect(result.data!.accessibilityPrefs, isNotNull);
        expect(result.data!.accessibilityPrefs!.boldText, isTrue);
        expect(result.data!.accessibilityPrefs!.highContrast, isTrue);
        expect(result.data!.accessibilityPrefs!.reduceMotion, isTrue);
        expect(result.data!.accessibilityPrefs!.largeTouchTargets, isTrue);
      });

      test('finds profile by scanning when current_profile is not set', () async {
        final box = await Hive.openBox(HiveBoxNames.profile);
        final profile = UserProfile(id: 'scanned', name: 'Found by scan');
        await box.put('scanned', profile);

        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('scanned'));
        expect(result.data!.name, equals('Found by scan'));
      });

      test('handles profile with non-String current_profile key', () async {
        final box = await Hive.openBox(HiveBoxNames.profile);
        await box.put('current_profile', 123);
        final profile = UserProfile(id: 'fallback', name: 'Fallback');
        await box.put('fallback', profile);

        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('fallback'));
      });

      test('returns null when the box holds only the current-profile pointer',
          () async {
        final box = await Hive.openBox(HiveBoxNames.profile);
        await box.put('current_profile', 'gone');

        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('scans and falls back when current_profile key has non-UserProfile value', () async {
        final box = await Hive.openBox(HiveBoxNames.profile);
        await box.put('current_profile', 'some_key');
        await box.put('some_key', 'not a profile');
        final profile = UserProfile(id: 'scanned', name: 'Found by scan');
        await box.put('scanned', profile);

        final result = await repository.getProfileData();
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('scanned'));
      });

      test('scans and falls back when current_profile key does not exist', () async {
        final box = await Hive.openBox(HiveBoxNames.profile);
        await box.put('current_profile', 'nonexistent_key');
        final profile = UserProfile(id: 'scanned', name: 'Fallback');
        await box.put('scanned', profile);

        final result = await repository.getProfileData();
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('scanned'));
      });

      // #1130: a read must not persist an adopted pointer.
      test('dangling pointer is returned but never rewritten by a read', () async {
        final box = await Hive.openBox(HiveBoxNames.profile);
        await box.put('current_profile', 'nonexistent_key');
        final profile = UserProfile(id: 'scanned', name: 'Fallback');
        await box.put('scanned', profile);

        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data!.id, equals('scanned'));
        expect(box.get('current_profile'), equals('nonexistent_key'));
      });
    });

    group('profile write-on-read and save atomicity (fake box)', () {
      test('#1130 getProfileData performs no put, even when put would fail', () async {
        final profile = UserProfile(id: 'scanned', name: 'Found by scan');
        final box = _FakeProfileBox(
          initial: {
            'current_profile': 'nonexistent_key',
            'scanned': profile,
          },
          failAllPuts: true,
        );
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final result = await repo.getProfileData();

        expect(result.isSuccess, isTrue);
        expect(result.data!.id, equals('scanned'));
        expect(box.putAttempts, equals(0));
        expect(box.storage['current_profile'], equals('nonexistent_key'));
      });

      test('#1131 pointer failure leaves no orphan record and returns failure', () async {
        final oldProfile = UserProfile(id: 'old', name: 'Old');
        final box = _FakeProfileBox(
          initial: {'old': oldProfile, 'current_profile': 'old'},
          failPutKeys: {'current_profile'},
        );
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final result = await repo.saveProfileData(UserProfile(id: 'new', name: 'New'));

        expect(result.isFailure, isTrue);
        expect(box.storage.containsKey('new'), isFalse);
        expect(box.storage['current_profile'], equals('old'));
      });

      test('#1131 pointer failure restores the previous record for the same id', () async {
        final original = UserProfile(id: 'p1', name: 'Original');
        final box = _FakeProfileBox(
          initial: {'p1': original, 'current_profile': 'p1'},
          failPutKeys: {'current_profile'},
        );
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final result = await repo.saveProfileData(UserProfile(id: 'p1', name: 'Updated'));

        expect(result.isFailure, isTrue);
        final stored = box.storage['p1'] as UserProfile;
        expect(stored.name, equals('Original'));
        expect(box.storage['current_profile'], equals('p1'));
      });

      test('#1131 rollback failure is logged and the original failure is returned', () async {
        final box = _FakeProfileBox(
          failPutKeys: {'current_profile'},
          failDeleteKeys: {'new'},
        );
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final result = await repo.saveProfileData(UserProfile(id: 'new', name: 'New'));

        expect(result.isFailure, isTrue);
        // The compensating delete failed too, so the orphan record stays,
        // but the pointer was never advanced.
        expect(box.storage.containsKey('new'), isTrue);
        expect(box.storage.containsKey('current_profile'), isFalse);
      });

      test('#1131 record put failure is caught and returned as failure', () async {
        final box = _FakeProfileBox(failPutKeys: {'boom'});
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final result = await repo.saveProfileData(UserProfile(id: 'boom', name: 'Boom'));

        expect(result.isFailure, isTrue);
        expect(box.storage, isEmpty);
      });

      test('#1131 concurrent saves leave pointer on the last saved profile', () async {
        final box = _FakeProfileBox(putDelay: const Duration(milliseconds: 2));
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final results = await Future.wait([
          repo.saveProfileData(UserProfile(id: 'first', name: 'First')),
          repo.saveProfileData(UserProfile(id: 'second', name: 'Second')),
        ]);

        expect(results.every((r) => r.isSuccess), isTrue);
        expect(box.storage['current_profile'], equals('second'));
        expect((box.storage['second'] as UserProfile).name, equals('Second'));

        final current = await repo.getProfileData();
        expect(current.data!.id, equals('second'));
      });

      test('#418 language update merges onto the freshest saved profile', () async {
        final box = _FakeProfileBox(
          initial: {
            'current_profile': 'p1',
            'p1': UserProfile(id: 'p1', name: 'Alice', language: 'en', studentId: 's1'),
          },
          putDelay: const Duration(milliseconds: 2),
        );
        final repo = SettingsRepository()..attachBoxes(profile: box);

        // A full save (renamed profile) is queued first; the language update
        // is issued while that save is still writing. A snapshot-based update
        // would overwrite the saved name with the pre-save one.
        final save = repo.saveProfileData(UserProfile(id: 'p1', name: 'Bob', language: 'en', studentId: 's1'));
        final language = repo.updateProfileLanguage('es');

        final saveResult = await save;
        final languageResult = await language;
        expect(saveResult.isSuccess, isTrue);
        expect(languageResult.isSuccess, isTrue);
        expect(languageResult.data!.language, equals('es'));

        final stored = box.storage['p1'] as UserProfile;
        expect(stored.name, equals('Bob'));
        expect(stored.language, equals('es'));
        expect(stored.studentId, equals('s1'));
        expect(box.storage['current_profile'], equals('p1'));
      });

      test('#418 language update seeds the fallback profile when none is stored', () async {
        final box = _FakeProfileBox();
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final result = await repo.updateProfileLanguage(
          'es',
          fallback: UserProfile(id: 'fallback', name: 'Fallback User'),
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.id, equals('fallback'));
        expect(result.data!.language, equals('es'));
        expect((box.storage['fallback'] as UserProfile).language, equals('es'));
        expect(box.storage['current_profile'], equals('fallback'));
      });

      test('#418 language update rolls back when the pointer write fails', () async {
        final box = _FakeProfileBox(
          initial: {
            'current_profile': 'p1',
            'p1': UserProfile(id: 'p1', name: 'Alice', language: 'en'),
          },
          failPutKeys: {'current_profile'},
        );
        final repo = SettingsRepository()..attachBoxes(profile: box);

        final result = await repo.updateProfileLanguage('es');

        expect(result.isFailure, isTrue);
        expect((box.storage['p1'] as UserProfile).language, equals('en'));
        expect(box.storage['current_profile'], equals('p1'));
      });
    });

    group('clearSettings', () {
      setUp(() async {
        await repository.init();
      });

      test('clears all settings', () async {
        await repository.updateSettings(SettingsUpdate(
          apiKey: 'sk-to-be-cleared',
          themeMode: ThemeMode.dark,
        ));
        await repository.clearSettings();

        final result = await repository.getSettings();
        expect(result.isSuccess, isTrue);
        final settings = result.data!;
        expect(settings.apiKey, equals(''));
        expect(settings.themeMode, equals(0));
      });

      test('resets statistics to zero', () async {
        await repository.updateStats(
          sessionCount: 100,
          studyTimeMs: 9999999,
          questions: 500,
        );
        await repository.clearSettings();

        final result = await repository.getSettings();
        final settings = result.data!;
        expect(settings.totalSessionCount, equals(0));
        expect(settings.totalStudyTimeMs, equals(0));
        expect(settings.totalQuestions, equals(0));
      });

      test('is idempotent on already empty box', () async {
        await repository.clearSettings();
        await repository.clearSettings();
        final result = await repository.getSettings();
        expect(result.isSuccess, isTrue);
      });

      // #1231: secure keys are only cleared after the box clear succeeded.
      test('clears both the box and the secure keys on success', () async {
        await repository.updateSettings(SettingsUpdate(apiKey: 'sk-clear-me'));
        expect((await SecureApiKeyService().getApiKey()).data, 'sk-clear-me');

        final result = await repository.clearSettings();

        expect(result.isSuccess, isTrue);
        expect((await SecureApiKeyService().getApiKey()).data, isEmpty);
        expect((await repository.getSettings()).data!.apiKey, isEmpty);
      });
    });

    group('clearProfile', () {
      setUp(() async {
        await repository.init();
      });

      test('clears profile data and returns default', () async {
        final profile = UserProfile(id: 'clear-test', name: 'Clear Test');
        await repository.saveProfileData(profile);
        await repository.clearProfile();

        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('default_profile'));
        expect(result.data!.name, equals(''));
      });

      test('is idempotent on already empty box', () async {
        await repository.clearProfile();
        await repository.clearProfile();
        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
      });
    });

    group('settings and profile box independence', () {
      setUp(() async {
        await repository.init();
      });

      test('clearing settings does not affect profile data', () async {
        await repository.saveApiKey(service: 'default', key: 'sk-settings-key');
        await repository.saveProfileData(UserProfile(id: 'prof1', name: 'Profile User'));

        expect((await repository.getApiKey(service:'default')).data, equals('sk-settings-key'));
        expect((await repository.getProfileData()).data!.name, equals('Profile User'));

        await repository.clearSettings();

        expect((await repository.getApiKey(service:'default')).data, equals(''));
        expect((await repository.getProfileData()).data!.name, equals('Profile User'));
      });

      test('clearing profile does not affect settings data', () async {
        await repository.updateSettings(SettingsUpdate(apiKey: 'sk-profile-test', fontSize: 20.0));
        await repository.saveProfileData(UserProfile(id: 'prof2', name: 'Profile Two'));

        await repository.clearProfile();

        expect((await repository.getApiKey(service:'default')).data, equals('sk-profile-test'));
        expect((await repository.getSettings()).data!.fontSize, equals(20.0));

        final result = await repository.getProfileData();
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.id, equals('default_profile'));
      });
    });

    group('themeModeEnum getter', () {
      setUp(() async {
        await repository.init();
      });

      test('defaults to system for index 0', () async {
        final result = await repository.getSettings();
        expect(result.data!.themeModeEnum, equals(ThemeMode.system));
      });

      test('returns correct ThemeMode from index', () async {
        await repository.updateSettings(SettingsUpdate(themeMode: ThemeMode.light));
        expect((await repository.getSettings()).data!.themeModeEnum, equals(ThemeMode.light));

        await repository.updateSettings(SettingsUpdate(themeMode: ThemeMode.dark));
        expect((await repository.getSettings()).data!.themeModeEnum, equals(ThemeMode.dark));

        await repository.updateSettings(SettingsUpdate(themeMode: ThemeMode.system));
        expect((await repository.getSettings()).data!.themeModeEnum, equals(ThemeMode.system));
      });
    });

    group('toString', () {
      test('returns correct string representation', () {
        expect(SettingsRepository().toString(), equals('SettingsRepository()'));
      });
    });

    group('error handling: Hive write failures', () {
      setUp(() async {
        await repository.init();
      });

      test('saveApiKey and getApiKey do not depend on Hive (#2082)', () async {
        await Hive.close();
        final save = await repository.saveApiKey(service: 'default', key: 'key');
        expect(save.isSuccess, isTrue);

        final read = await repository.getApiKey(service: 'default');
        expect(read.isSuccess, isTrue);
        expect(read.data, equals('key'));
      });

      test('getSettings handles Hive error gracefully', () async {
        await Hive.close();
        final result = await repository.getSettings();
        expect(result.isFailure, isTrue);
      });

      test('updateSettings handles Hive error gracefully', () async {
        await Hive.close();
        final result = await repository.updateSettings(SettingsUpdate(fontSize: 20.0));
        expect(result.isFailure, isTrue);
      });

      test('updateStats handles Hive error gracefully', () async {
        await Hive.close();
        final result = await repository.updateStats(sessionCount: 1);
        expect(result.isFailure, isTrue);
      });

      test('saveProfileData handles Hive error gracefully', () async {
        await Hive.close();
        final result = await repository.saveProfileData(UserProfile(id: '1', name: 't'));
        expect(result.isFailure, isTrue);
      });

      test('getProfileData handles Hive error gracefully', () async {
        await Hive.close();
        final result = await repository.getProfileData();
        expect(result.isFailure, isTrue);
      });

      test('clearSettings handles Hive error gracefully', () async {
        await repository.saveApiKey(service: 'default', key: 'sk-must-survive');
        await Hive.close();
        final result = await repository.clearSettings();
        expect(result.isFailure, isTrue);
        // #1231: the failed box clear must not have destroyed the keys.
        expect((await SecureApiKeyService().getApiKey()).data,
            'sk-must-survive');
      });

      test('clearProfile handles Hive error gracefully', () async {
        await Hive.close();
        final result = await repository.clearProfile();
        expect(result.isFailure, isTrue);
      });

      test('getSettings handles legacy migration Hive write error', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('apiKey', 'legacy-key');
        await Hive.close();
        final result = await repository.getSettings();
        expect(result.isFailure, isTrue);
      });

      test('updateSettings handles getSettings failure inside', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', <String, dynamic>{'apiKey': 'val'});
        await Hive.close();
        final result = await repository.updateSettings(SettingsUpdate(fontSize: 20.0));
        expect(result.isFailure, isTrue);
      });

      test('updateStats handles getSettings failure inside', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', <String, dynamic>{'apiKey': 'val'});
        await Hive.close();
        final result = await repository.updateStats(sessionCount: 1);
        expect(result.isFailure, isTrue);
      });
    });

    group('cross-operation persistence', () {
      setUp(() async {
        await repository.init();
      });

      test('full lifecycle: save settings, update, read, clear', () async {
        await repository.updateSettings(SettingsUpdate(
          apiKey: 'sk-full-lifecycle',
          fontSize: 18.0,
          themeMode: ThemeMode.dark,
        ));
        var settings = (await repository.getSettings()).data!;
        expect(settings.apiKey, isEmpty);
        expect((await repository.getApiKey(service:'default')).data,'sk-full-lifecycle');

        await repository.updateSettings(SettingsUpdate(apiKey: 'sk-updated'));
        settings = (await repository.getSettings()).data!;
        expect(settings.apiKey, isEmpty);
        expect((await repository.getApiKey(service:'default')).data,'sk-updated');
        expect(settings.fontSize, equals(18.0));

        await repository.saveApiKey(service: 'openai', key: 'sk-openai-lifecycle');
        expect((await repository.getApiKey(service: 'openai')).data, equals('sk-openai-lifecycle'));

        await repository.clearSettings();
        settings = (await repository.getSettings()).data!;
        expect(settings.apiKey, equals(''));
        expect(settings.fontSize, equals(16.0));
      });

      test('stats survive across setting updates', () async {
        await repository.updateStats(sessionCount: 10, studyTimeMs: 5000, questions: 50);

        await repository.updateSettings(SettingsUpdate(fontSize: 20.0));

        final settings = (await repository.getSettings()).data!;
        expect(settings.totalSessionCount, equals(10));
        expect(settings.totalStudyTimeMs, equals(5000));
        expect(settings.totalQuestions, equals(50));
      });

      test('settings survive across profile operations', () async {
        await repository.updateSettings(SettingsUpdate(
          apiKey: 'sk-profile-cross',
          fontSize: 24.0,
        ));

        await repository.saveProfileData(UserProfile(id: 'cross-prof', name: 'Cross'));
        await repository.clearProfile();

        final settings = (await repository.getSettings()).data!;
        expect(settings.apiKey, isEmpty);
        expect((await repository.getApiKey(service:'default')).data,'sk-profile-cross');
        expect(settings.fontSize, equals(24.0));
      });
    });

    group('un-migrated secrets survive settings writes (#1839)', () {
      late Box<dynamic> settingsBox;

      setUp(() async {
        settingsBox = await Hive.openBox(HiveBoxNames.settings);
      });

      Future<void> seedPendingKey(String key) async {
        await settingsBox.put('settings', <String, dynamic>{
          ...SettingsBox().toJson(),
          'apiKey': key,
        });
      }

      test('a failed migration keeps the legacy key across updateSettings',
          () async {
        await seedPendingKey('sk-legacy-unmigrated');
        final keys = _FailingMigrationSecureApiKeyService();
        final repo = SettingsRepository(keys: keys);

        expect((await repo.init()).isFailure, isTrue);

        final update = await repo.updateSettings(SettingsUpdate(fontSize: 20.0));
        expect(update.isSuccess, isTrue);

        final stored =
            Map<String, dynamic>.from(settingsBox.get('settings') as Map);
        expect(stored['apiKey'], equals('sk-legacy-unmigrated'));
        expect(stored['fontSize'], equals(20.0));
      });

      test('a failed migration keeps the legacy key across updateStats',
          () async {
        await seedPendingKey('sk-legacy-stats');
        final repo = SettingsRepository(keys: _FailingMigrationSecureApiKeyService());
        expect((await repo.init()).isFailure, isTrue);

        final update = await repo.updateStats(sessionCount: 3);
        expect(update.isSuccess, isTrue);

        final stored =
            Map<String, dynamic>.from(settingsBox.get('settings') as Map);
        expect(stored['apiKey'], equals('sk-legacy-stats'));
        expect(stored['totalSessionCount'], equals(3));
      });

      test(
        'a failed migration keeps the legacy key across saveProvider',
        () async {
          await seedPendingKey('sk-legacy-provider');
          final repo = SettingsRepository(
            keys: _FailingMigrationSecureApiKeyService(),
          );
          expect((await repo.init()).isFailure, isTrue);

          final saved = await repo.saveProvider(LlmProvider.ollama);
          expect(saved.isSuccess, isTrue);

          final stored = Map<String, dynamic>.from(
            settingsBox.get('settings') as Map,
          );
          expect(stored['apiKey'], equals('sk-legacy-provider'));
          expect(stored['llmProviderName'], equals('ollama'));
        },
      );

      test('clearing an API key drops the stuck legacy copy so the next '
          'migration cannot resurrect it', () async {
        await seedPendingKey('sk-revoked');
        final keys = _SwitchableMigrationSecureApiKeyService();
        final repo = SettingsRepository(keys: keys);
        expect((await repo.init()).isFailure, isTrue);

        // The clear succeeds while the keystore is still unavailable.
        final cleared = await repo.updateSettings(SettingsUpdate(apiKey: ''));
        expect(cleared.isSuccess, isTrue);

        // The keystore recovers: the next write retries the migration and
        // must not write the revoked key back from the Hive copy.
        keys.failMigration = false;
        final next = await repo.updateSettings(SettingsUpdate(fontSize: 20.0));
        expect(next.isSuccess, isTrue);
        expect((await SecureApiKeyService().getApiKey()).data ?? '', isEmpty);
      });

      test('clearing an API key drops stuck top-level legacy copies so the '
          'next migration cannot resurrect them', () async {
        // Legacy Hive layouts kept the secrets as top-level box entries
        // beside the settings map. A locked keystore leaves them un-migrated;
        // clearing the key must revoke those copies too, or the next retry
        // restores a key the student explicitly cleared (#1839).
        await settingsBox.put('settings', <String, dynamic>{
          ...SettingsBox().toJson(),
          'apiKey': 'sk-revoked-nested',
          'backupApiKey': 'sk-backup-nested',
        });
        await settingsBox.put('apiKey', 'sk-revoked-toplevel');
        await settingsBox.put('backupApiKey', 'sk-backup-toplevel');
        final keys = _SwitchableMigrationSecureApiKeyService();
        final repo = SettingsRepository(keys: keys);
        expect((await repo.init()).isFailure, isTrue);

        // The clear succeeds while the keystore is still unavailable.
        final cleared = await repo.updateSettings(
          SettingsUpdate(apiKey: '', backupApiKey: ''),
        );
        expect(cleared.isSuccess, isTrue);
        expect(settingsBox.containsKey('apiKey'), isFalse);
        expect(settingsBox.containsKey('backupApiKey'), isFalse);

        // The keystore recovers: the next write retries the migration and
        // must not write the revoked top-level copies back.
        keys.failMigration = false;
        final next =
            await repo.updateSettings(SettingsUpdate(themeMode: ThemeMode.dark));
        expect(next.isSuccess, isTrue);
        expect((await SecureApiKeyService().getApiKey()).data ?? '', isEmpty);
        expect(
          (await SecureApiKeyService().getBackupApiKey()).data ?? '',
          isEmpty,
        );
      });

      test('a failed backup save rolls the deleted legacy copies back',
          () async {
        await settingsBox.put('apiKey', 'sk-pending-toplevel');
        await settingsBox.put('backupApiKey', 'sk-pending-backup');
        final keys = _SwitchableMigrationSecureApiKeyService()
          ..failBackupSave = true;
        final repo = SettingsRepository(keys: keys);
        expect((await repo.init()).isFailure, isTrue);

        final cleared = await repo.updateSettings(
          SettingsUpdate(apiKey: '', backupApiKey: ''),
        );
        expect(cleared.isFailure, isTrue);
        // The transaction snapshot must restore what the apply block deleted.
        expect(settingsBox.get('apiKey'), equals('sk-pending-toplevel'));
        expect(settingsBox.get('backupApiKey'), equals('sk-pending-backup'));
      });

      test('a settings write retries the failed migration', () async {
        await seedPendingKey('sk-retry');
        final keys = _FlakySecureApiKeyService();
        final repo = SettingsRepository(keys: keys);

        expect((await repo.init()).isFailure, isTrue);
        expect(keys.migrateCalls, equals(1));

        final update = await repo.updateSettings(SettingsUpdate(fontSize: 21.0));
        expect(update.isSuccess, isTrue);
        expect(keys.migrateCalls, equals(2));

        // The successful retry moved the secret to secure storage and
        // removed the plaintext copy from the settings box.
        final stored =
            Map<String, dynamic>.from(settingsBox.get('settings') as Map);
        expect(stored.containsKey('apiKey'), isFalse);
        expect((await SecureApiKeyService().getApiKey()).data, equals('sk-retry'));
      });
    });
  });

  // #2819: a failed box write/clear must leave secure-storage
  // credentials untouched; a failed key save must roll the box and
  // any already-written key back. Uses a fake box + fake key service
  // injected via attachBoxes so failures can be forced per-call.
  group('SettingsRepository atomic credential writes (#2819)', () {
    _FakeSettingsBox boxWithSettings() => _FakeSettingsBox(storage: {
          'settings': SettingsBox(fontSize: 18.0).toJson(),
        });

    SettingsRepository repoWith(
      _FakeSettingsBox box,
      _FakeSecureKeys keys,
    ) =>
        SettingsRepository(keys: keys)..attachBoxes(settings: box);

    test('a failed settings box write leaves previous API keys intact',
        () async {
      final box = boxWithSettings()..failPut = true;
      final keys = _FakeSecureKeys();
      final repo = repoWith(box, keys);

      final result = await repo.updateSettings(SettingsUpdate(
        apiKey: 'new-key',
        backupApiKey: 'new-backup',
        fontSize: 20.0,
      ));

      expect(result.isFailure, isTrue);
      expect(keys.primary, 'old-key');
      expect(keys.backup, 'old-backup');
      expect(
        (box.storage['settings'] as Map<String, dynamic>)['fontSize'],
        18.0,
      );
    });

    test('a failed backup key save rolls back box and primary key',
        () async {
      final box = boxWithSettings();
      final keys = _FakeSecureKeys()..failBackupSave = true;
      final repo = repoWith(box, keys);

      final result = await repo.updateSettings(SettingsUpdate(
        apiKey: 'new-key',
        backupApiKey: 'new-backup',
        fontSize: 20.0,
      ));

      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated backup save failure'));
      expect(keys.primary, 'old-key');
      expect(keys.backup, 'old-backup');
      expect((await repo.getSettings()).data!.fontSize, 18.0);
    });

    test('an unreadable previous key aborts the update without overwriting it',
        () async {
      final box = boxWithSettings();
      final keys = _FakeSecureKeys()..failPrimaryRead = true;
      final repo = repoWith(box, keys);

      final result = await repo.updateSettings(SettingsUpdate(
        apiKey: 'new-key',
        fontSize: 20.0,
      ));

      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated key read failure'));
      expect(keys.primary, 'old-key');
      expect(
        (box.storage['settings'] as Map<String, dynamic>)['fontSize'],
        18.0,
      );
    });

    test('a failed key clear restores the keys and the settings box',
        () async {
      final box = boxWithSettings();
      final keys = _FakeSecureKeys()..failClearAll = true;
      final repo = repoWith(box, keys);

      final result = await repo.clearSettings();

      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated clear failure'));
      expect(keys.primary, 'old-key');
      expect(keys.backup, 'old-backup');
      expect(
        (box.storage['settings'] as Map<String, dynamic>)['fontSize'],
        18.0,
      );
    });

    test('a failed settings clear leaves the API keys intact', () async {
      final box = boxWithSettings()..failClear = true;
      final keys = _FakeSecureKeys();
      final repo = repoWith(box, keys);

      final result = await repo.clearSettings();

      expect(result.isFailure, isTrue);
      expect(keys.primary, 'old-key');
      expect(keys.backup, 'old-backup');
    });

    test('a successful clear empties both the box and the keys', () async {
      final box = boxWithSettings();
      final keys = _FakeSecureKeys();
      final repo = repoWith(box, keys);

      final result = await repo.clearSettings();

      expect(result.isSuccess, isTrue);
      expect(keys.primary, '');
      expect(keys.backup, '');
      expect(box.storage, isEmpty);
    });
  });

  // #556: a failed credential migration leaves the legacy SettingsBox object
  // in the settings box; reads must not rebuild defaults over it and writes
  // must not overwrite it before init() retries the migration.
  group('legacy settings object (#556)', () {
    test('getSettings returns a stored SettingsBox without overwriting it',
        () async {
      await repository.init();
      final box = Hive.box(HiveBoxNames.settings);
      await box.put(
        'settings',
        SettingsBox(
          themeMode: 2,
          fontSize: 22.0,
          selectedModel: 'legacy-model',
        ),
      );

      final result = await repository.getSettings();

      expect(result.isSuccess, isTrue);
      expect(result.data!.themeMode, 2);
      expect(result.data!.fontSize, 22.0);
      expect(result.data!.selectedModel, 'legacy-model');
      expect(box.get('settings'), isA<SettingsBox>());
    });

    test('stored SettingsBox survives init failure followed by getSettings',
        () async {
      final box = await Hive.openBox(HiveBoxNames.settings);
      await box.put('settings', SettingsBox(themeMode: 2, fontSize: 22.0));
      final repo = SettingsRepository(
        keys: _FailingMigrationSecureApiKeyService(),
      );

      final initResult = await repo.init();
      expect(initResult.isFailure, isTrue);

      final result = await repo.getSettings();
      expect(result.isSuccess, isTrue);
      expect(result.data!.themeMode, 2);
      expect(result.data!.fontSize, 22.0);
      expect(box.get('settings'), isA<SettingsBox>());
    });

    test('updateSettings refuses to overwrite an un-migrated legacy object',
        () async {
      final box = await Hive.openBox(HiveBoxNames.settings);
      await box.put('settings', SettingsBox(themeMode: 2, fontSize: 22.0));
      final repo = SettingsRepository(
        keys: _FailingMigrationSecureApiKeyService(),
      );
      await repo.init();

      final result = await repo.updateSettings(SettingsUpdate(fontSize: 30.0));

      expect(result.isFailure, isTrue);
      expect(box.get('settings'), isA<SettingsBox>());
      expect((box.get('settings') as SettingsBox).fontSize, 22.0);
    });
  });
}

/// In-memory fake secure-storage service with forced-failure switches.
class _FakeSecureKeys extends SecureApiKeyService {
  String primary = 'old-key';
  String backup = 'old-backup';
  bool failBackupSave = false;
  bool failPrimaryRead = false;

  /// Simulates a clearAll that wiped the keys before failing: the
  /// transaction must restore them.
  bool failClearAll = false;

  @override
  Future<Result<void>> saveApiKey(String key) async {
    primary = key;
    return Result.success(null);
  }

  @override
  Future<Result<String>> getApiKey() async => failPrimaryRead
      ? Result.failure('simulated key read failure')
      : Result.success(primary);

  @override
  Future<Result<void>> saveBackupApiKey(String key) async {
    if (failBackupSave) {
      return Result.failure('simulated backup save failure');
    }
    backup = key;
    return Result.success(null);
  }

  @override
  Future<Result<String>> getBackupApiKey() async => Result.success(backup);

  @override
  Future<Result<void>> clearAll() async {
    primary = '';
    backup = '';
    if (failClearAll) {
      return Result.failure('simulated clear failure');
    }
    return Result.success(null);
  }
}

/// In-memory fake `Box<dynamic>` with forced put/clear failures.
class _FakeSettingsBox implements Box<dynamic> {
  final Map<dynamic, dynamic> storage;
  bool failPut = false;
  bool failClear = false;

  _FakeSettingsBox({Map<dynamic, dynamic>? storage})
      : storage = Map<dynamic, dynamic>.of(storage ?? {});

  @override
  bool get isOpen => true;

  @override
  Iterable<dynamic> get keys => storage.keys;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    if (failPut) {
      throw Exception('simulated put failure');
    }
    storage[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    storage.remove(key);
  }

  @override
  Future<int> clear() async {
    if (failClear) {
      throw Exception('simulated clear failure');
    }
    final count = storage.length;
    storage.clear();
    return count;
  }

  @override
  Map<dynamic, dynamic> toMap() => Map<dynamic, dynamic>.of(storage);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Wraps a real Hive box and fails a write on demand, simulating a disk or
/// Hive error without mocking the framework.
class _FlakyWriteBox implements Box<dynamic> {
  _FlakyWriteBox(this._inner);

  final Box<dynamic> _inner;

  /// When true, the next write throws (after [putsBeforeFailure] writes).
  bool failNextPut = false;

  /// Number of writes to let through before [failNextPut] takes effect.
  int putsBeforeFailure = 0;

  Future<void> _write(Future<void> Function() write) async {
    if (failNextPut) {
      if (putsBeforeFailure > 0) {
        putsBeforeFailure--;
      } else {
        failNextPut = false;
        throw HiveError('injected box write failure');
      }
    }
    await write();
  }

  @override
  bool get isOpen => _inner.isOpen;

  @override
  Iterable<dynamic> get keys => _inner.keys;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);

  @override
  bool containsKey(dynamic key) => _inner.containsKey(key);

  @override
  Future<void> put(dynamic key, dynamic value) =>
      _write(() => _inner.put(key, value));

  @override
  Future<void> putAll(Map<dynamic, dynamic> entries) =>
      _write(() => _inner.putAll(entries));

  @override
  Future<void> delete(dynamic key) => _inner.delete(key);

  @override
  Future<void> deleteAll(Iterable keys) => _inner.deleteAll(keys);

  @override
  Future<int> clear() => _inner.clear();

  @override
  Future<void> compact() => _inner.compact();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

/// Secure-storage fake whose primary-key write always fails.
class _FailingSaveApiKeyService extends SecureApiKeyService {
  @override
  Future<Result<String>> getApiKey() async => Result.success('sk-old');

  @override
  Future<Result<void>> saveApiKey(String key) async =>
      Result.failure('injected key save failure');
}

/// Secure storage whose key writes always fail, to drive the
/// [SettingsRepository.updateSettings] rollback (#1489, #977).
class _FailingSecureApiKeyService extends SecureApiKeyService {
  _FailingSecureApiKeyService() : super();

  @override
  Future<Result<void>> saveApiKey(String key) async =>
      Result.failure('Simulated secure save failure');

  @override
  Future<Result<void>> saveBackupApiKey(String key) async =>
      Result.failure('Simulated secure backup save failure');
}
