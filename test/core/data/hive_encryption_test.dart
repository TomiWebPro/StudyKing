import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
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
}
