import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_type_ids.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

class _LegacySettings {}

/// A typeId-4 frame from before the keys moved to secure storage: fields 0
/// and 28 hold them, and field 31 does not exist yet.
class _LegacySettingsAdapter extends TypeAdapter<_LegacySettings> {
  @override
  int get typeId => 4;

  @override
  _LegacySettings read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, _LegacySettings obj) {
    const fields = <int, Object>{
      0: 'legacy-secret',
      1: 'https://legacy.url',
      28: 'backup-secret',
    };
    writer.writeByte(fields.length);
    for (final field in fields.entries) {
      writer
        ..writeByte(field.key)
        ..write(field.value);
    }
  }
}

/// A store that forgets its keys on restart, like the web build's.
class _VolatileKeyService extends SecureApiKeyService {
  @override
  bool get isDurable => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    dir = await Directory.systemTemp.createTemp('legacy_settings_');
    Hive.init(dir.path);
    Hive.registerAdapter(_LegacySettingsAdapter(), override: true);
    final old = await Hive.openBox<dynamic>('settings');
    await old.put('settings', _LegacySettings());
    await old.close();
    visitHiveAdapters(<T>(TypeAdapter<T> adapter) {
      Hive.registerAdapter<T>(adapter, override: true);
    });
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await HiveInitializer.closeAll();
    await dir.delete(recursive: true);
  });

  test('keys in a legacy binary frame reach secure storage (#3936)', () async {
    final repository = SettingsRepository();

    expect((await repository.init()).isSuccess, isTrue);

    final keys = SecureApiKeyService();
    expect((await keys.getApiKey()).data, 'legacy-secret');
    expect((await keys.getBackupApiKey()).data, 'backup-secret');
    final settings = (await repository.getSettings()).data!;
    expect(settings.apiBaseUrl, 'https://legacy.url');
    expect(settings.weeklyDigestEnabled, isTrue);
  });

  test('a volatile key store keeps the persistent copy (#1791)', () async {
    final repository = SettingsRepository(keys: _VolatileKeyService());

    expect((await repository.init()).isSuccess, isTrue);

    // A restart: the store is empty, the box still has the keys.
    FlutterSecureStorage.setMockInitialValues({});
    expect((await SettingsRepository().init()).isSuccess, isTrue);
    expect((await SecureApiKeyService().getApiKey()).data, 'legacy-secret');
  });

  test('a cleared key is not brought back by the kept copy', () async {
    final repository = SettingsRepository(keys: _VolatileKeyService());
    await repository.init();

    await repository.saveApiKey(service: 'default', key: '');

    FlutterSecureStorage.setMockInitialValues({});
    await SettingsRepository().init();
    expect((await SecureApiKeyService().getApiKey()).data, isEmpty);
  });
}
