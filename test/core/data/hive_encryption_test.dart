import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/dashboard/data/adapters/badge_adapter.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

void main() {
  test(
    'migrates plaintext data and protects the original on key mismatch',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      Hive.init(dir.path);
      addTearDown(() async {
        await HiveInitializer.closeAll();
        await dir.delete(recursive: true);
      });
      final plain = await Hive.openBox('settings');
      await plain.putAll({
        'apiKey': 'legacy-secret',
        'apiKey_openai': 'service-secret',
        'settings': {
          'backupApiKey': 'backup-secret',
          'selectedModel': 'private-model',
        },
      });
      await plain.close();
      final repo = SettingsRepository();
      expect((await repo.init()).isSuccess, isTrue);
      expect((await repo.getApiKey(service: 'openai')).data, 'service-secret');
      expect((await repo.getApiKey(service: 'default')).data, 'legacy-secret');
      expect(
        (await SecureApiKeyService().getBackupApiKey()).data,
        'backup-secret',
      );
      expect(
        Hive.box('settings').toMap().toString(),
        isNot(contains('apiKey')),
      );
      expect(
        Hive.box('settings').toMap().toString(),
        isNot(contains('secret')),
      );
      await HiveInitializer.closeAll();
      final file = File('${dir.path}/settings.hive');
      final bytes = await file.readAsBytes();
      expect(latin1.decode(bytes), isNot(contains('private-model')));
      const storage = FlutterSecureStorage();
      const name = 'studyking_data_key_v1';
      final original = await storage.read(key: name);
      await storage.write(
        key: name,
        value: base64Encode(Hive.generateSecureKey()),
      );
      await expectLater(
        HiveInitializer.box<dynamic>('settings'),
        throwsA(anything),
      );
      expect(await file.readAsBytes(), bytes);
      await storage.write(key: name, value: original);
      final reopened = await HiveInitializer.box<dynamic>('settings');
      expect(reopened.get('settings')['selectedModel'], 'private-model');
    },
  );

  group('startup storage contract', _storageContractTests);
}

/// Records, at every adapter write, whether the staging box still exists on
/// disk. Used to pin the phase-2 ordering: staging may only be deleted after
/// the restored rows are flushed into the target box.
final List<bool> _stagingExistsDuringWrite = [];
String? _observedStagingDir;

class _ObservingBadgeAdapter extends BadgeModelAdapter {
  @override
  void write(BinaryWriter writer, BadgeModel obj) {
    final dir = _observedStagingDir;
    if (dir != null) {
      _stagingExistsDuringWrite.add(
        File('$dir/badges_sk_staging.hive').existsSync(),
      );
    }
    super.write(writer, obj);
  }
}

void _storageContractTests() {
  const keyName = 'studyking_data_key_v1';
  const manifestName = 'sk_cipher_v1';
  late Directory dir;

  setUpAll(() {
    Hive.registerAdapter(_ObservingBadgeAdapter());
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('hive_contract_');
    Hive.init(dir.path);
    _stagingExistsDuringWrite.clear();
    _observedStagingDir = null;
  });

  tearDown(() async {
    await HiveInitializer.closeAll();
    await Hive.close();
    FlutterSecureStorage.setMockInitialValues({});
    await dir.delete(recursive: true);
  });

  test(
    'missing key on an existing installation throws and never provisions a replacement key',
    () async {
      // An existing installation: the encrypted manifest is on disk but the
      // secure-storage key is gone (e.g. after a device restore).
      final manifest = await Hive.openBox<int>(manifestName);
      await manifest.put('settings', 2);
      await manifest.flush();
      await manifest.close();

      await expectLater(
        HiveInitializer.box<dynamic>('settings'),
        throwsA(isA<StateError>()),
      );

      const storage = FlutterSecureStorage();
      expect(
        await storage.read(key: keyName),
        isNull,
        reason: 'a missing key must never be replaced by a fresh one',
      );
    },
  );

  test(
    'phase-1 recovery restores every record and keeps staging until the phase-2 flush',
    () async {
      final key = Hive.generateSecureKey();
      FlutterSecureStorage.setMockInitialValues({keyName: base64Encode(key)});
      final cipher = HiveAesCipher(key);

      final manifest = await Hive.openBox<int>(
        manifestName,
        encryptionCipher: cipher,
      );
      await manifest.put('badges', 1);
      await manifest.flush();
      await manifest.close();

      final records = {
        'k1': BadgeModel(
          id: 'first_attempt_s1',
          studentId: 's1',
          name: 'First Step',
          description: 'first',
        ),
        'k2': BadgeModel(
          id: 'century_s1',
          studentId: 's1',
          name: 'Century',
          description: 'century',
        ),
      };
      final staging = await Hive.openBox<List>(
        'badges_sk_staging',
        encryptionCipher: cipher,
      );
      await staging.putAll({
        for (final e in records.entries) e.key: [e.value],
      });
      await staging.flush();
      await staging.close();

      // Observe the target-box writes of the recovery: staging must still
      // exist while they are flushed (deleting it early loses data if phase 2
      // is interrupted).
      _observedStagingDir = dir.path;
      final box = await HiveInitializer.box<BadgeModel>('badges');
      _observedStagingDir = null;

      expect(
        _stagingExistsDuringWrite,
        isNotEmpty,
        reason: 'phase 2 must write the restored rows through the adapter',
      );
      expect(
        _stagingExistsDuringWrite.every((exists) => exists),
        isTrue,
        reason: 'staging must be removed only after the phase-2 flush',
      );
      expect(box.get('k1')!.definitionId, 'first_attempt');
      expect(box.get('k2')!.definitionId, 'century');
      expect(await Hive.boxExists('badges_sk_staging'), isFalse);
      expect(Hive.box<int>(manifestName).get('badges'), 2);
    },
  );
}
