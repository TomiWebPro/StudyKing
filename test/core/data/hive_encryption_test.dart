import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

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

    test(
      'a concurrent box() call during the plaintext upgrade shares the '
      'encrypted handle (#1404)',
      () async {
        await withTempHive((dir) async {
          final legacy = await Hive.openBox<dynamic>('settings');
          await legacy.putAll({
            for (var i = 0; i < 300; i++) 'key$i': 'value$i',
          });
          await legacy.close();

          final first = HiveInitializer.box<dynamic>('settings');
          // Wait until the upgrade has both the legacy plaintext box (open
          // under the canonical name) and its staging box open: the exact
          // window where the raw-open fast path used to hand out the
          // plaintext handle.
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (!(Hive.isBoxOpen('settings') &&
              Hive.isBoxOpen('settings_sk_staging'))) {
            if (DateTime.now().isAfter(deadline)) {
              fail('the plaintext -> encrypted upgrade did not start');
            }
            await Future<void>.delayed(Duration.zero);
          }

          final second = await HiveInitializer.box<dynamic>('settings');
          final firstBox = await first;

          expect(
            identical(firstBox, second),
            isTrue,
            reason: 'both callers must share the in-flight encrypted open',
          );
          // A write through the concurrent handle must survive the upgrade.
          await second.put('race', 'survives');
          await HiveInitializer.closeAll();

          final reopened = await HiveInitializer.box<dynamic>('settings');
          expect(reopened.get('race'), 'survives');
          expect(reopened.get('key0'), 'value0');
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
}
