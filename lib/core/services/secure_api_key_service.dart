import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:studyking/core/errors/result.dart';

class SecureApiKeyService {
  static const _primary = 'sk_api_key';
  static const _backup = 'sk_backup_api_key';
  static const _prefix = 'sk_provider_';
  static final _session = <String, String>{};
  final FlutterSecureStorage _storage;

  SecureApiKeyService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  Future<String?> _read(String name) async =>
      kIsWeb ? _session[name] : await _storage.read(key: name);

  Future<void> _write(String name, String value) async {
    if (kIsWeb) {
      if (value.isEmpty) {
        _session.remove(name);
      } else {
        _session[name] = value;
      }
    } else if (value.isEmpty) {
      await _storage.delete(key: name);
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

  Future<Result<String?>> getForService(String service) => Result.capture(
    () async => service == 'default'
        ? await _read(_primary) ?? ''
        : await _read('$_prefix$service'),
    context: 'getForService',
  );

  Future<Result<void>> clearAll() => Result.capture(() async {
    await _write(_primary, '');
    await _write(_backup, '');
    final names = kIsWeb ? _session.keys : (await _storage.readAll()).keys;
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
