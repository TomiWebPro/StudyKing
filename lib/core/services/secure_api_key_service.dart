import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class SecureApiKeyService {
  static const _primary = 'sk_api_key';
  static const _backup = 'sk_backup_api_key';
  static const _prefix = 'sk_provider_';
  static const _namespace = 'studyking_api_keys';
  static final _session = <String, String>{};
  static final Logger _logger = const Logger('SecureApiKeyService');

  /// Dedicated vault for the provider API keys.
  ///
  /// `resetOnError: false` stops the Android plugin from permanently
  /// erasing every stored key when a Keystore read/decrypt fails: the
  /// default wipes the whole storage on any error (#3804). The dedicated
  /// namespace additionally isolates these keys from other secure stores
  /// (the Hive data key has its own, see `hive_initializer.dart`).
  @visibleForTesting
  static const apiKeyStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: _namespace,
    ),
  );

  /// Where builds before the isolation stored the API keys. Only read to
  /// migrate a key into [apiKeyStorage]; `resetOnError` is disabled so the
  /// migration read cannot wipe it either.
  static const _legacyStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  final FlutterSecureStorage _storage;
  final FlutterSecureStorage _legacy;

  SecureApiKeyService({
    FlutterSecureStorage? storage,
    FlutterSecureStorage? legacyStorage,
  }) : _storage = storage ?? apiKeyStorage,
       _legacy = legacyStorage ?? _legacyStorage;

  /// Whether a written key survives a restart. The web build only holds keys
  /// in memory, so callers must keep their persistent copy (#1791).
  bool get isDurable => !kIsWeb;

  Future<Result<String?>> _read(String name) async {
    if (kIsWeb) return Result.success(_session[name]);
    final current = await Result.capture(() => _storage.read(key: name));
    if (current.isFailure) {
      _logger.w(
        'API-key vault is unreadable; stored keys were not modified',
        current.error,
      );
      return Result.failure(current.error, errorKind: current.errorKind);
    }
    if (current.data != null) return current;
    return _migrateFromLegacy(name);
  }

  /// Moves a key written by an older build into the isolated vault.
  ///
  /// The legacy copy is deleted only after the new copy is read back, so a
  /// failed migration never loses the key. A failing legacy read is
  /// surfaced instead of being treated as an empty vault.
  Future<Result<String?>> _migrateFromLegacy(String name) async {
    final legacyResult = await Result.capture(() => _legacy.read(key: name));
    if (legacyResult.isFailure) {
      _logger.w(
        'Legacy API-key vault is unreadable; no key was migrated',
        legacyResult.error,
      );
      return Result.failure(
        legacyResult.error,
        errorKind: legacyResult.errorKind,
      );
    }
    final legacy = legacyResult.data;
    if (legacy == null) return Result.success(null);
    final migrated = await Result.capture(() async {
      await _storage.write(key: name, value: legacy);
      final readBack = await _storage.read(key: name);
      if (readBack != legacy) return false;
      await _legacy.delete(key: name);
      return true;
    });
    if (migrated.isFailure || migrated.data != true) {
      final error = migrated.error ?? 'Secure storage verification failed';
      _logger.w('Failed to migrate an API key into the isolated vault', error);
      return Result.failure(error, errorKind: migrated.errorKind);
    }
    return Result.success(legacy);
  }

  Future<Result<List<String>>> _allNames() async {
    final names = <String>{};
    for (final storage in [_storage, _legacy]) {
      final all = await Result.capture(() => storage.readAll());
      if (all.isFailure) {
        _logger.w(
          'API-key vault is unreadable; stored keys were not modified',
          all.error,
        );
        return Result.failure(all.error, errorKind: all.errorKind);
      }
      names.addAll(all.data!.keys);
    }
    return Result.success(names.toList());
  }

  Future<void> _write(String name, String value) async {
    if (kIsWeb) {
      if (value.isEmpty) {
        _session.remove(name);
      } else {
        _session[name] = value;
      }
    } else if (value.isEmpty) {
      await _storage.delete(key: name);
      await _legacy.delete(key: name);
    } else {
      await _storage.write(key: name, value: value);
    }
  }

  Future<Result<void>> saveApiKey(String key) =>
      Result.capture(() => _write(_primary, key), context: 'saveApiKey');
  Future<Result<String>> getApiKey() async =>
      (await _read(_primary)).map((value) => value ?? '');
  Future<Result<void>> saveBackupApiKey(String key) =>
      Result.capture(() => _write(_backup, key), context: 'saveBackupApiKey');
  Future<Result<String>> getBackupApiKey() async =>
      (await _read(_backup)).map((value) => value ?? '');

  /// Saves the key for one provider [service].
  ///
  /// The primary `sk_api_key` (used by the active/default provider) is only
  /// written for the `default` service. A provider-scoped save writes
  /// `sk_provider_<service>` and leaves the default key untouched, so
  /// configuring one provider can never clobber another's key (#1429).
  /// Each service's own key is authoritative for that service: [getForService]
  /// reads `sk_api_key` for `default` and `sk_provider_<service>` otherwise.
  Future<Result<void>> saveForService(String service, String key) =>
      Result.capture(() async {
        // Each service owns its own slot: saving a per-service credential
        // (e.g. Jev) must never overwrite the active primary key.
        if (service == 'default') {
          await _write(_primary, key);
        } else {
          await _write('$_prefix$service', key);
        }
      }, context: 'saveForService');

  Future<Result<String?>> getForService(String service) async =>
      service == 'default'
      ? (await _read(_primary)).map((value) => value ?? '')
      : await _read('$_prefix$service');

  Future<Result<void>> clearAll() async {
    // Enumerate before deleting so an unreadable vault fails without
    // partially clearing anything.
    final List<String> names;
    if (kIsWeb) {
      names = _session.keys.toList();
    } else {
      final all = await _allNames();
      if (all.isFailure) {
        return Result.failure(all.error, errorKind: all.errorKind);
      }
      names = all.data!;
    }
    return Result.capture(() async {
      await _write(_primary, '');
      await _write(_backup, '');
      for (final name in names.where((n) => n.startsWith(_prefix)).toList()) {
        await _write(name, '');
      }
    }, context: 'clearApiKeys');
  }

  Future<Result<void>> migrateFromHive(
    String primary,
    String backup, {
    Map<String, String> services = const {},
  }) async {
    final keys = {
      _primary: primary,
      _backup: backup,
      for (final e in services.entries) '$_prefix${e.key}': e.value,
    };
    for (final entry in keys.entries) {
      if (entry.value.isEmpty) continue;
      final existing = await _read(entry.key);
      if (existing.isFailure) {
        return Result.failure(existing.error, errorKind: existing.errorKind);
      }
      if ((existing.data ?? '').isNotEmpty) continue;
      final written = await Result.capture(
        () => _write(entry.key, entry.value),
        context: 'migrateApiKeys',
      );
      if (written.isFailure) return written;
      final readBack = await _read(entry.key);
      if (readBack.isFailure) {
        return Result.failure(readBack.error, errorKind: readBack.errorKind);
      }
      if (readBack.data != entry.value) {
        return Result.failure('Secure storage verification failed');
      }
    }
    return Result.success(null);
  }

  /// Whether [name] is a settings-box entry that legacy builds used for a
  /// plaintext API key: the primary `apiKey`, `backupApiKey` or a per-service
  /// `apiKey_<service>`.
  ///
  /// The schema lives next to the secure storage that owns the keys, so the
  /// startup migration and the backup restore classify entries identically
  /// instead of each re-implementing it (#1484).
  static bool isLegacySecretKey(Object? name) =>
      name is String &&
      (name == 'apiKey' || name == 'backupApiKey' || name.startsWith('apiKey_'));


}



/// A redacted reference for synchronous request builders. Sharing this
/// reference avoids copying a credential into provider and config snapshots.
final class ApiCredential {
  final String _secret;
  const ApiCredential(this._secret);

  /// Resolves a credential [read] against the [previous] credential.
  ///
  /// A failed read keeps [previous]: the credential may exist but be
  /// unreadable (a locked keyring, a migration error), so a failure must never
  /// be masked as an empty key. A successful read is authoritative, including
  /// an intentionally empty one - absent is not unreadable.
  static ApiCredential resolve(Result<String?> read, ApiCredential previous) =>
      read.when(
        success: (value) => ApiCredential(value ?? ''),
        failure: (_) => previous,
      );

  String reveal()=>_secret;
  bool get isEmpty=>_secret.isEmpty;
  bool get isNotEmpty=>_secret.isNotEmpty;
  @override
  String toString()=>'ApiCredential(redacted)';
}
