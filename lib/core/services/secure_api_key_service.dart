import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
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

  /// Moves the legacy plaintext credentials in [values] - settings-box
  /// entries or settings-record fields named `apiKey`, `backupApiKey` or
  /// `apiKey_<service>` - into secure storage.
  Future<Result<void>> migrateLegacyCredentials(Map<dynamic, dynamic> values) {
    String read(String name) =>
        values[name] is String ? values[name] as String : '';
    return migrateFromHive(
      read('apiKey'),
      read('backupApiKey'),
      services: {
        for (final name in values.keys.whereType<String>())
          if (name.startsWith('apiKey_')) name.substring(7): read(name),
      },
    );
  }

  /// Migrates every legacy credential still stored in the settings [box] to
  /// secure storage and drops it from the box.
  ///
  /// Covers the standalone entries plus any credential fields merged into the
  /// `settings` record at [settingsKey]. The credential migration otherwise
  /// only runs at startup, so a restore that puts pre-migration keys back
  /// into Hive must scrub them in the same run (#1484).
  Future<Result<void>> migrateLegacyKeysFromBox(
    Box<dynamic> box, {
    String settingsKey = 'settings',
  }) async {
    try {
      final stored = box.get(settingsKey);
      final record = stored is Map
          ? Map<String, dynamic>.from(stored)
          : <String, dynamic>{};
      final recordSecrets = record.keys.where(isLegacySecretKey).toList();
      final names = box.keys.where(isLegacySecretKey).toList();
      if (names.isEmpty && recordSecrets.isEmpty) return Result.success(null);
      final migrated = await migrateLegacyCredentials({
        for (final name in names) name: box.get(name),
        ...record,
      });
      if (migrated.isFailure) return migrated;
      if (recordSecrets.isNotEmpty) {
        await box.put(
          settingsKey,
          record..removeWhere((key, _) => isLegacySecretKey(key)),
        );
      }
      await box.deleteAll(names);
      await box.compact();
      return Result.success(null);
    } catch (e) {
      return Result.failure('migrateLegacyKeysFromBox failed: $e');
    }
  }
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
