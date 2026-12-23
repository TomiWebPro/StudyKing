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
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

void main() {
  // First: setUpAll registers the observing badge adapter; HiveInitializer's
  // later adapter registration skips already-registered typeIds.
  group('startup storage contract', _storageContractTests);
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
      const storage = HiveInitializer.dataKeyStorage;
      const name = 'studyking_data_key_v1';
      final original = await storage.read(key: name);
      await storage.write(
        key: name,
        value: base64Encode(Hive.generateSecureKey()),
      );
      await expectLater(
        HiveInitializer.box<dynamic>('settings'),
        throwsA(
          isA<HiveKeyUnavailableException>().having(
            (e) => e.message,
            'message',
            contains('does not match the existing data'),
          ),
        ),
      );
      expect(await file.readAsBytes(), bytes);
      await storage.write(key: name, value: original);
      final reopened = await HiveInitializer.box<dynamic>('settings');
      expect(reopened.get('settings')['selectedModel'], 'private-model');
    },
  );

  test(
    'a missing data key is an explicit recoverable error, not data loss',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      Hive.init(dir.path);
      addTearDown(() async {
        await HiveInitializer.closeAll();
        await dir.delete(recursive: true);
      });
      final box = await HiveInitializer.box<dynamic>('settings');
      await box.put('sentinel', 'still-here');
      await HiveInitializer.closeAll();

      const storage = HiveInitializer.dataKeyStorage;
      const name = 'studyking_data_key_v1';
      final original = await storage.read(key: name);
      expect(original, isNotNull);
      await storage.delete(key: name);

      await expectLater(
        HiveInitializer.box<dynamic>('settings'),
        throwsA(
          isA<HiveKeyUnavailableException>().having(
            (e) => e.message,
            'message',
            contains('Retry after unlocking the device'),
          ),
        ),
      );
      // The failure must not silently provision a new key: the encrypted
      // box is still there and stays readable once the key is restored.
      expect(await storage.read(key: name), isNull);

      await storage.write(key: name, value: original);
      final reopened = await HiveInitializer.box<dynamic>('settings');
      expect(reopened.get('sentinel'), 'still-here');
    },
  );

  group('startup recovery', () {
    const storage = HiveInitializer.dataKeyStorage;
    const keyName = 'studyking_data_key_v1';

    Future<void> withTempHive(Future<void> Function(Directory dir) body) async {
      final dir = await Directory.systemTemp.createTemp();
      Hive.init(dir.path);
      final originalKey = await storage.read(key: keyName);
      addTearDown(() async {
        await HiveInitializer.closeAll();
        if (originalKey == null) {
          await storage.delete(key: keyName);
        } else {
          await storage.write(key: keyName, value: originalKey);
        }
        await dir.delete(recursive: true);
      });
      await body(dir);
    }

    Matcher keyUnavailableWith(String messagePart) => throwsA(
      isA<HiveKeyUnavailableException>().having(
        (e) => e.message,
        'message',
        contains(messagePart),
      ),
    );

    test(
      'clearStorageKey deletes the data key and every encrypted box file',
      () async {
        await withTempHive((dir) async {
          final box = await HiveInitializer.box<dynamic>('settings');
          await box.put('sentinel', 'encrypted');
          final key = await storage.read(key: keyName);
          expect(key, isNotNull);
          expect(await Hive.boxExists('settings'), isTrue);

          await HiveInitializer.clearStorageKey();

          expect(await storage.read(key: keyName), isNull);
          expect(Hive.isBoxOpen('settings'), isFalse);
          expect(await Hive.boxExists('settings'), isFalse);
          expect(await Hive.boxExists('sk_cipher_v1'), isFalse);
          expect(File('${dir.path}/settings.hive').existsSync(), isFalse);

          // The next open provisions a fresh key: the old ciphertext is
          // unreadable and the app keeps working.
          final reopened = await HiveInitializer.box<dynamic>('settings');
          expect(reopened.get('sentinel'), isNull);
          expect(await storage.read(key: keyName), isNot(key));
        });
      },
    );

    test(
      'a lost manifest with encrypted boxes aborts without reprovisioning',
      () async {
        await withTempHive((dir) async {
          final box = await HiveInitializer.box<dynamic>('settings');
          await box.put('sentinel', 'encrypted');
          await HiveInitializer.closeAll();
          final key = await storage.read(key: keyName);
          expect(key, isNotNull);
          await Hive.deleteBoxFromDisk('sk_cipher_v1');

          await expectLater(
            HiveInitializer.box<dynamic>('settings'),
            keyUnavailableWith('manifest is missing'),
          );
          // The surviving key must not be replaced by a fresh one.
          expect(await storage.read(key: keyName), key);
          expect(await Hive.boxExists('sk_cipher_v1'), isFalse);
        });
      },
    );

    test('a lost manifest and key never provisions a new key', () async {
      await withTempHive((dir) async {
        final box = await HiveInitializer.box<dynamic>('settings');
        await box.put('sentinel', 'encrypted');
        await HiveInitializer.closeAll();
        await Hive.deleteBoxFromDisk('sk_cipher_v1');
        await storage.delete(key: keyName);

        await expectLater(
          HiveInitializer.box<dynamic>('settings'),
          keyUnavailableWith('manifest is missing'),
        );
        expect(await storage.read(key: keyName), isNull);
      });
    });

    test(
      'a mangled stored key is a permanent failure, not a raw crash',
      () async {
        await withTempHive((dir) async {
          final box = await HiveInitializer.box<dynamic>('settings');
          await box.put('sentinel', 'encrypted');
          await HiveInitializer.closeAll();

          for (final mangled in <String>[
            'not-base64',
            base64Encode(<int>[1, 2, 3]),
          ]) {
            await storage.write(key: keyName, value: mangled);
            await expectLater(
              HiveInitializer.box<dynamic>('settings'),
              throwsA(
                isA<HiveKeyUnavailableException>().having(
                  (e) => e.kind.isPermanent,
                  'kind.isPermanent',
                  isTrue,
                ),
              ),
              reason: 'stored key "$mangled" must be a permanent failure',
            );
            // Only the confirmed reset may replace an unusable key: a
            // failed open must never silently re-provision it.
            expect(await storage.read(key: keyName), mangled);
          }
        });
      },
    );

    test('closeAll closes Hive and surfaces the startup error', () async {
      await withTempHive((dir) async {
        final box = await HiveInitializer.box<dynamic>('settings');
        await box.put('sentinel', 'encrypted');
        await HiveInitializer.closeAll();
        final key = await storage.read(key: keyName);
        expect(key, isNotNull);
        await storage.write(
          key: keyName,
          value: base64Encode(Hive.generateSecureKey()),
        );
        await Hive.openBox<dynamic>('teardown_probe');

        final starting = HiveInitializer.initialize();
        final closing = HiveInitializer.closeAll();
        await expectLater(closing, throwsA(isA<HiveKeyUnavailableException>()));
        await expectLater(
          starting,
          throwsA(isA<HiveKeyUnavailableException>()),
        );
        expect(Hive.isBoxOpen('teardown_probe'), isFalse);
        expect(Hive.isBoxOpen('sk_cipher_v1'), isFalse);

        // A corrected key is retryable without restarting the process.
        await storage.write(key: keyName, value: key);
        final reopened = await HiveInitializer.box<dynamic>('settings');
        expect(reopened.get('sentinel'), 'encrypted');
      });
    });

    test(
      'a corrupt legacy record keeps the plaintext box and startup proceeds',
      () async {
        await withTempHive((dir) async {
          final legacy = await Hive.openBox<dynamic>('topics');
          await legacy.put('bad', 'not-a-topic');
          await legacy.close();
          final file = File('${dir.path}/topics.hive');
          final before = await file.readAsBytes();

          await HiveInitializer.initialize();
          expect(Hive.isBoxOpen('topics'), isTrue);

          await HiveInitializer.closeAll();
          expect(await file.readAsBytes(), before);
        });
      },
    );

    test('a corrupt lesson recap does not abort startup or repeat', () async {
      await withTempHive((dir) async {
        final legacy = await Hive.openBox<dynamic>('lesson_recaps');
        await legacy.put('bad', 'not-a-recap');
        await legacy.close();

        await HiveInitializer.initialize();

        final versions = Hive.box<int>('db_version');
        expect(versions.get('recaps45'), 1);
        expect(
          Hive.box<LessonRecapModel>('lesson_recaps').keys,
          contains('bad'),
        );
      });
    });
  });

  group('HiveKeyUnavailableException kinds (#3403)', () {
    test('every constructor carries its kind', () {
      expect(
        const HiveKeyUnavailableException.missingKey().kind,
        HiveKeyFailureKind.missingKey,
      );
      expect(
        HiveKeyUnavailableException.unreadable(StateError('keystore')).kind,
        HiveKeyFailureKind.unreadable,
      );
      expect(
        const HiveKeyUnavailableException.unwritable().kind,
        HiveKeyFailureKind.unwritable,
      );
      expect(
        const HiveKeyUnavailableException.manifestMissing().kind,
        HiveKeyFailureKind.manifestMissing,
      );
      expect(
        HiveKeyUnavailableException.keyMismatch(StateError('bad key')).kind,
        HiveKeyFailureKind.keyMismatch,
      );
    });

    test('only unrecoverable kinds are permanent', () {
      const permanent = {
        HiveKeyFailureKind.missingKey,
        HiveKeyFailureKind.manifestMissing,
        HiveKeyFailureKind.keyMismatch,
      };
      for (final kind in HiveKeyFailureKind.values) {
        expect(
          kind.isPermanent,
          permanent.contains(kind),
          reason:
              '$kind must ${permanent.contains(kind) ? '' : 'not '}'
              'offer a destructive reset',
        );
      }
    });
  });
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
        throwsA(
          isA<HiveKeyUnavailableException>()
              .having((e) => e.kind, 'kind', HiveKeyFailureKind.missingKey),
        ),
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
