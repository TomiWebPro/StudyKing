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

  Future<String?> _read(String name) async {
    if (kIsWeb) return _session[name];
    final String? current;
    try {
      current = await _storage.read(key: name);
    } catch (e) {
      _logger.w('API-key vault is unreadable; stored keys were not modified', e);
      rethrow;
    }
    if (current != null) return current;
    return _migrateFromLegacy(name);
  }

  /// Moves a key written by an older build into the isolated vault.
  ///
  /// The legacy copy is deleted only after the new copy is read back, so a
  /// failed migration never loses the key. A failing legacy read is
  /// surfaced instead of being treated as an empty vault.
  Future<String?> _migrateFromLegacy(String name) async {
    final legacy = await _legacy.read(key: name);
    if (legacy == null) return null;
    try {
      await _storage.write(key: name, value: legacy);
      if (await _storage.read(key: name) != legacy) {
        throw StateError('Secure storage verification failed');
      }
      await _legacy.delete(key: name);
    } catch (e) {
      _logger.w('Failed to migrate an API key into the isolated vault', e);
      rethrow;
    }
    return legacy;
  }

  Future<List<String>> _allNames() async {
    final names = <String>{};
    for (final storage in [_storage, _legacy]) {
      try {
        names.addAll((await storage.readAll()).keys);
      } catch (e) {
        _logger.w('API-key vault is unreadable; stored keys were not modified', e);
        rethrow;
      }
    }
    return names.toList();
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
  Future<Result<String>> getApiKey() => Result.capture(
    () async => await _read(_primary) ?? '',
    context: 'getApiKey',
  );
  Future<Result<void>> saveBackupApiKey(String key) =>
      Result.capture(() => _write(_backup, key), context: 'saveBackupApiKey');
  Future<Result<String>> getBackupApiKey() => Result.capture(
    () async => await _read(_backup) ?? '',
    context: 'getBackupApiKey',
  );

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

  Future<Result<String?>> getForService(String service) => Result.capture(
    () async => service == 'default'
        ? await _read(_primary) ?? ''
        : await _read('$_prefix$service'),
    context: 'getForService',
  );

  Future<Result<void>> clearAll() => Result.capture(() async {
    // Enumerate before deleting so an unreadable vault fails without
    // partially clearing anything.
    final names = kIsWeb ? _session.keys.toList() : await _allNames();
    await _write(_primary, '');
    await _write(_backup, '');
    for (final name in names.where((n) => n.startsWith(_prefix)).toList()) {
      await _write(name, '');
    }
  }, context: 'clearApiKeys');

  Future<Result<void>> migrateFromHive(
    String primary,
    String backup, {
    Map<String, String> services = const {},
  }) => Result.capture(() async {
    final keys = {
      _primary: primary,
      _backup: backup,
      for (final e in services.entries) '$_prefix${e.key}': e.value,
    };
    for (final entry in keys.entries) {
      if (entry.value.isEmpty || (await _read(entry.key) ?? '').isNotEmpty) {continue;}
      await _write(entry.key, entry.value);
      if (await _read(entry.key) != entry.value) {throw StateError('Secure storage verification failed');}
    }
  }, context: 'migrateApiKeys');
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
