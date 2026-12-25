import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value != null) {
      _store[key] = value;
    } else {
      _store.remove(key);
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return _store[key];
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _store.remove(key);
  }

  @override
  Future<bool> containsKey({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return _store.containsKey(key);
  }

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return Map.from(_store);
  }
}

void main() {
  group('SecureApiKeyService', () {
    late InMemoryFlutterSecureStorage storage;
    late SecureApiKeyService service;

    setUp(() {
      storage = InMemoryFlutterSecureStorage();
      service = SecureApiKeyService(storage: storage);
    });

    test('per-service key has its own slot, is removable and is wiped by '
        'clearAll without touching the primary key', () async {
      await service.saveApiKey('primary');
      await service.saveBackupApiKey('backup');
      await service.saveForService('jev', 'decision');
      expect((await service.getForService('jev')).data, 'decision');
      // Saving a per-service credential must not overwrite the active key.
      expect((await service.getApiKey()).data, 'primary');
      expect((await service.getBackupApiKey()).data, 'backup');
      await service.saveForService('jev', '');
      expect((await service.getForService('jev')).data ?? '', isEmpty);
      await service.saveForService('jev', 'again');
      await service.clearAll();
      expect((await service.getForService('jev')).data ?? '', isEmpty);
    });

    test('default service still reads and writes the primary key', () async {
      await service.saveForService('default', 'main');
      expect((await service.getApiKey()).data, 'main');
      expect((await service.getForService('default')).data, 'main');
    });

    group('saveApiKey', () {
      test('stores API key', () async {
        await service.saveApiKey('test-api-key');
        final stored = await storage.read(key: 'sk_api_key');
        expect(stored, 'test-api-key');
      });

      test('deletes API key when empty string provided', () async {
        await service.saveApiKey('test-api-key');
        await service.saveApiKey('');
        final stored = await storage.read(key: 'sk_api_key');
        expect(stored, isNull);
      });
    });

    group('getApiKey', () {
      test('returns saved API key', () async {
        await service.saveApiKey('test-api-key');
        final result = await service.getApiKey();
        expect(result.data, 'test-api-key');
      });

      test('returns empty string when no key saved', () async {
        final result = await service.getApiKey();
        expect(result.data, '');
      });
    });

    group('saveBackupApiKey', () {
      test('stores backup API key', () async {
        await service.saveBackupApiKey('backup-key');
        final stored = await storage.read(key: 'sk_backup_api_key');
        expect(stored, 'backup-key');
      });

      test('deletes backup API key when empty string provided', () async {
        await service.saveBackupApiKey('backup-key');
        await service.saveBackupApiKey('');
        final stored = await storage.read(key: 'sk_backup_api_key');
        expect(stored, isNull);
      });
    });

    group('getBackupApiKey', () {
      test('returns saved backup API key', () async {
        await service.saveBackupApiKey('backup-key');
        final result = await service.getBackupApiKey();
        expect(result.data, 'backup-key');
      });

      test('returns empty string when no backup key saved', () async {
        final result = await service.getBackupApiKey();
        expect(result.data, '');
      });
    });

    group('saveForService / getForService', () {
      test('saving a provider service leaves the default key unchanged', () async {
        await service.saveApiKey('default-key');

        final result = await service.saveForService('openai', 'openai-key');

        expect(result.isSuccess, isTrue);
        expect(await storage.read(key: 'sk_api_key'), 'default-key');
        expect(await storage.read(key: 'sk_provider_openai'), 'openai-key');
      });

      test('saving the default service writes the primary key', () async {
        final result = await service.saveForService('default', 'new-default');

        expect(result.isSuccess, isTrue);
        expect(await storage.read(key: 'sk_api_key'), 'new-default');
      });

      test('getForService returns the primary key for default', () async {
        await service.saveApiKey('primary-key');

        final result = await service.getForService('default');

        expect(result.data, 'primary-key');
      });

      test('getForService returns the provider key for a provider service', () async {
        await service.saveForService('openai', 'openai-key');

        final result = await service.getForService('openai');

        expect(result.data, 'openai-key');
      });

      test('provider and default keys do not leak into each other', () async {
        await service.saveApiKey('default-key');
        await service.saveForService('openai', 'openai-key');

        expect((await service.getForService('default')).data, 'default-key');
        expect((await service.getForService('openai')).data, 'openai-key');
      });
    });

    group('clearAll', () {
      test('removes both API keys', () async {
        await service.saveApiKey('key1');
        await service.saveBackupApiKey('key2');
        await service.clearAll();
        expect((await service.getApiKey()).data, '');
        expect((await service.getBackupApiKey()).data, '');
      });
    });

    group('migrateFromHive', () {
      test('migrates API key from Hive when secure storage is empty', () async {
        await service.migrateFromHive('hive-key', 'hive-backup');
        expect((await service.getApiKey()).data, 'hive-key');
        expect((await service.getBackupApiKey()).data, 'hive-backup');
      });

      test('does not overwrite existing API key', () async {
        await service.saveApiKey('existing-key');
        await service.migrateFromHive('hive-key', 'hive-backup');
        expect((await service.getApiKey()).data, 'existing-key');
      });

      test('does not overwrite existing backup API key', () async {
        await service.saveBackupApiKey('existing-backup');
        await service.migrateFromHive('hive-key', 'hive-backup');
        expect((await service.getBackupApiKey()).data, 'existing-backup');
      });

      test('handles empty Hive keys gracefully', () async {
        await service.migrateFromHive('', '');
        expect((await service.getApiKey()).data, '');
        expect((await service.getBackupApiKey()).data, '');
      });
    });
  });

  group('ApiCredential.resolve', () {
    const previous = ApiCredential('previous-key');

    test('keeps the previous credential when the read fails', () {
      final resolved = ApiCredential.resolve(
        Result<String?>.failure('keyring locked'),
        previous,
      );

      expect(resolved.reveal(), 'previous-key');
    });

    test('clears the credential when the read succeeds empty', () {
      final resolved = ApiCredential.resolve(
        Result<String?>.success(''),
        previous,
      );

      expect(resolved.isEmpty, isTrue);
    });

    test('treats a successful null read as absent', () {
      final resolved = ApiCredential.resolve(
        Result<String?>.success(null),
        previous,
      );

      expect(resolved.isEmpty, isTrue);
    });

    test('replaces the credential when the read succeeds with a value', () {
      final resolved = ApiCredential.resolve(
        Result<String?>.success('stored-key'),
        previous,
      );

      expect(resolved.reveal(), 'stored-key');
    });

    test('keeps the previous credential when the read fails with no '
        'previous value', () {
      final resolved = ApiCredential.resolve(
        Result<String?>.failure('keyring locked'),
        const ApiCredential(''),
      );

      expect(resolved.isEmpty, isTrue);
    });
  });
}
