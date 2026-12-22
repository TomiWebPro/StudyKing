import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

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

void main() {
  late Directory hiveDir;
  late SettingsRepository repository;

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
}
