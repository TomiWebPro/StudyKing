import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

final _logger = Logger('SettingsRepositoryUpdateAtomicityTest');

/// A settings box whose writes fail, simulating a closed box or a full disk.
class _ThrowingPutBox implements Box<dynamic> {
  _ThrowingPutBox(this._inner);

  final Box<dynamic> _inner;

  @override
  bool get isOpen => _inner.isOpen;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);

  @override
  Future<void> put(dynamic key, dynamic value) async =>
      throw HiveError('injected settings write failure');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

/// A settings box whose reads fail, simulating corrupted storage.
class _ThrowingGetBox implements Box<dynamic> {
  _ThrowingGetBox(this._inner);

  final Box<dynamic> _inner;

  @override
  bool get isOpen => _inner.isOpen;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      throw HiveError('injected settings read failure');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

/// Secure key service whose writes fail while reads keep working.
class _FailingSaveKeyService extends SecureApiKeyService {
  @override
  Future<Result<void>> saveApiKey(String key) async =>
      Result.failure('injected secure storage failure');

  @override
  Future<Result<void>> saveBackupApiKey(String key) async =>
      Result.failure('injected secure storage failure');
}

/// Secure key service whose migration write fails.
class _FailingMigrateKeyService extends SecureApiKeyService {
  @override
  Future<Result<void>> migrateFromHive(
    String primary,
    String backup, {
    Map<String, String> services = const {},
  }) async =>
      Result.failure('injected secure storage failure');
}

/// A box that fails only when [throwingKey] is written.
class _ThrowingKeyBox implements Box<dynamic> {
  _ThrowingKeyBox(this._inner, this._throwingKey);

  final Box<dynamic> _inner;
  final dynamic _throwingKey;

  @override
  bool get isOpen => _inner.isOpen;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);

  @override
  Map<dynamic, dynamic> toMap() => Map<dynamic, dynamic>.from(_inner.toMap());

  @override
  Future<void> put(dynamic key, dynamic value) async {
    if (key == _throwingKey) {
      throw HiveError('injected write failure for $key');
    }
    await _inner.put(key, value);
  }

  @override
  Future<void> putAll(Map<dynamic, dynamic> entries) => _inner.putAll(entries);

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) =>
      _inner.deleteAll(keys.toList());

  @override
  bool containsKey(dynamic key) => _inner.containsKey(key);

  @override
  Future<void> delete(dynamic key) => _inner.delete(key);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

/// A box whose first [deleteAll] fails and whose retry succeeds, so the
/// migration's plaintext-removal retry is observable.
class _ThrowOnceDeleteBox implements Box<dynamic> {
  _ThrowOnceDeleteBox(this._inner);

  final Box<dynamic> _inner;
  int deleteAttempts = 0;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);

  @override
  Iterable<dynamic> get keys => _inner.keys;

  @override
  Map<dynamic, dynamic> toMap() => Map<dynamic, dynamic>.from(_inner.toMap());

  @override
  Future<void> put(dynamic key, dynamic value) => _inner.put(key, value);

  @override
  Future<void> putAll(Map<dynamic, dynamic> entries) => _inner.putAll(entries);

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    deleteAttempts++;
    if (deleteAttempts == 1) {
      throw HiveError('injected delete failure');
    }
    await _inner.deleteAll(keys.toList());
  }

  @override
  Future<void> flush() => _inner.flush();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

/// A box whose clear fails, simulating a closed box or a full disk.
class _ThrowingClearBox implements Box<dynamic> {
  _ThrowingClearBox(this._inner);

  final Box<dynamic> _inner;

  @override
  bool get isOpen => _inner.isOpen;

  // Delegated so clearSettings' two-store transaction snapshot/rollback
  // (master) reaches the injected clear failure instead of failing earlier.
  @override
  Map<dynamic, dynamic> toMap() => Map<dynamic, dynamic>.from(_inner.toMap());

  @override
  Future<void> put(dynamic key, dynamic value) => _inner.put(key, value);

  @override
  Future<void> delete(dynamic key) => _inner.delete(key);

  @override
  Future<int> clear() async => throw HiveError('injected clear failure');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

void main() {
  late Directory hiveDir;
  late SettingsRepository repository;

  setUpAll(() {
    // Register the adapters the repository writes through: without them the
    // first Hive put throws "unknown type" and write-failure tests would pass
    // before any fix (#331 gate-3 blocker 2).
    try {
      Hive.registerAdapter(SettingsBoxAdapter());
    } catch (e, st) {
      _logger.w('SettingsBoxAdapter already registered: $e', e, st);
    }
    try {
      Hive.registerAdapter(UserProfileAdapter());
    } catch (e, st) {
      _logger.w('UserProfileAdapter already registered: $e', e, st);
    }
    try {
      Hive.registerAdapter(AccessibilityPreferencesAdapter());
    } catch (e, st) {
      _logger.w(
        'AccessibilityPreferencesAdapter already registered: $e',
        e,
        st,
      );
    }
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    hiveDir = await Directory.systemTemp.createTemp('settings_atomicity_');
    Hive.init(hiveDir.path);
    repository = SettingsRepository();
    await repository.init();
  });

  tearDown(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  group('updateSettings write ordering (#1489)', () {
    test('a failing settings box write leaves the previous key readable',
        () async {
      await repository.updateSettings(SettingsUpdate(fontSize: 16.0));
      await repository.saveApiKey(service: 'default', key: 'sk-previous');
      final box = Hive.box(HiveBoxNames.settings);
      repository.attachBoxes(settings: _ThrowingPutBox(box));

      final result = await repository.updateSettings(
        SettingsUpdate(apiKey: 'sk-new', fontSize: 20.0),
      );

      expect(result.isFailure, isTrue);
      expect(
        (await repository.getApiKey(service: 'default')).data,
        'sk-previous',
      );
    });

    test('the success path persists both the key and the settings', () async {
      final result = await repository.updateSettings(
        SettingsUpdate(apiKey: 'sk-saved', fontSize: 20.0),
      );

      expect(result.isSuccess, isTrue);
      expect((await repository.getApiKey(service: 'default')).data, 'sk-saved');
      expect((await repository.getSettings()).data!.fontSize, 20.0);
    });

    test('a failing key write rolls the settings record back', () async {
      await repository.updateSettings(SettingsUpdate(fontSize: 18.0));
      final failing = SettingsRepository(keys: _FailingSaveKeyService());
      await failing.init();

      final result = await failing.updateSettings(
        SettingsUpdate(apiKey: 'sk-new', fontSize: 24.0),
      );

      expect(result.isFailure, isTrue);
      expect((await failing.getSettings()).data!.fontSize, 18.0);
    });

    test('a failing backup key write rolls the settings record back',
        () async {
      await repository.updateSettings(SettingsUpdate(fontSize: 18.0));
      final failing = SettingsRepository(keys: _FailingSaveKeyService());
      await failing.init();

      final result = await failing.updateSettings(
        SettingsUpdate(backupApiKey: 'sk-backup-new', fontSize: 24.0),
      );

      expect(result.isFailure, isTrue);
      expect((await failing.getSettings()).data!.fontSize, 18.0);
    });
  });

  group('auxiliary settings values', () {
    test('a read before init reports the missing box', () {
      final uninitialized = SettingsRepository();

      final result =
          uninitialized.readAuxiliaryValue<int>('dailyCapMinutes', defaultValue: 0);

      expect(result.isFailure, isTrue);
    });

    test('a throwing box read is reported as a failure', () async {
      repository.attachBoxes(
        settings: _ThrowingGetBox(Hive.box(HiveBoxNames.settings)),
      );

      final result =
          repository.readAuxiliaryValue<int>('dailyCapMinutes', defaultValue: 0);

      expect(result.isFailure, isTrue);
    });

    test('a throwing box write is reported as a failure', () async {
      repository.attachBoxes(
        settings: _ThrowingPutBox(Hive.box(HiveBoxNames.settings)),
      );

      final result = await repository.saveAuxiliaryValue('dailyCapMinutes', 30);

      expect(result.isFailure, isTrue);
    });
  });

  group('write failure paths', () {
    test('updateStats reports a throwing box write', () async {
      // Prime a complete settings record so getSettings does not itself write
      // defaults through the throwing box.
      await repository.updateSettings(SettingsUpdate(fontSize: 16.0));
      repository.attachBoxes(
        settings: _ThrowingPutBox(Hive.box(HiveBoxNames.settings)),
      );

      final result = await repository.updateStats(questions: 1);

      expect(result.isFailure, isTrue);
    });

    test('clearSettings reports a throwing box clear', () async {
      repository.attachBoxes(
        settings: _ThrowingPutBox(Hive.box(HiveBoxNames.settings)),
      );

      final result = await repository.clearSettings();

      expect(result.isFailure, isTrue);
    });
  });

  group('credential migration atomicity (#331)', () {
    test(
        'a failing batch names the box, keeps the settings record and '
        'still removes the plaintext keys', () async {
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('settings', <String, dynamic>{
        'fontSize': 16.0,
        'apiKey_openai': 'sk-embedded',
      });
      await box.put('apiKey', 'sk-plaintext');
      final throwing = _ThrowOnceDeleteBox(box);

      final result = await repository.migrateCredentials(throwing);

      expect(result.isFailure, isTrue);
      expect(result.error, contains('settings'));
      expect(throwing.deleteAttempts, 2,
          reason: 'the retry after the rollback must run');
      expect(box.containsKey('apiKey'), isFalse,
          reason: 'no plaintext secret may survive');
      expect(box.get('settings'), {'fontSize': 16.0},
          reason: 'rollback must not restore embedded plaintext keys');
      expect(jsonEncode(box.toMap()), isNot(contains('sk-embedded')),
          reason: 'no plaintext secret may remain anywhere in the box');
      expect((await repository.getApiKey(service: 'openai')).data, 'sk-embedded');
      expect(
        (await repository.getApiKey(service: 'default')).data,
        'sk-plaintext',
        reason: 'the secure copy was written before the batch',
      );
    });

    test('a failing secure migration leaves the box untouched', () async {
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('settings', <String, dynamic>{'fontSize': 18.0});
      await box.put('apiKey', 'sk-keep');
      final failing = SettingsRepository(keys: _FailingMigrateKeyService());
      final before = Map<dynamic, dynamic>.from(box.toMap());

      final result = await failing.migrateCredentials(box);

      expect(result.isFailure, isTrue);
      expect(box.toMap(), before);
    });

    test('a successful migration removes the plaintext keys', () async {
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('apiKey', 'sk-plain');

      final result = await repository.migrateCredentials(box);

      expect(result.isSuccess, isTrue);
      expect(box.containsKey('apiKey'), isFalse);
      expect(
        (await repository.getApiKey(service: 'default')).data,
        'sk-plain',
      );
    });
  });

  group('saveProfileData atomicity (#331)', () {
    test('a failing pointer write rolls the profile entry back', () async {
      final box = Hive.box(HiveBoxNames.profile);
      repository.attachBoxes(profile: _ThrowingKeyBox(box, 'current_profile'));

      final result = await repository
          .saveProfileData(UserProfile(id: 'profile-1', name: 'P'));

      expect(result.isFailure, isTrue);
      expect(result.error, contains('profile'));
      expect(result.error, contains('current_profile'),
          reason: 'the pointer write must be the failing step - a failure on '
              'the profile record write would prove nothing');
      expect(box.containsKey('profile-1'), isFalse);
      expect(box.containsKey('current_profile'), isFalse);
    });
  });

  group('clearSettings ordering (#1231)', () {
    test('a failing box clear leaves the secure keys intact', () async {
      await repository.saveApiKey(service: 'default', key: 'sk-survivor');
      final box = Hive.box(HiveBoxNames.settings);
      repository.attachBoxes(settings: _ThrowingClearBox(box));

      final result = await repository.clearSettings();

      expect(result.isFailure, isTrue);
      expect(
        (await repository.getApiKey(service: 'default')).data,
        'sk-survivor',
        reason: 'the irreversible key clear must not run before the box clear',
      );
    });
  });
}
