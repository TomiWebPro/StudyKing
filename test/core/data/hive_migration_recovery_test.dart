import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';

/// A temporary Hive home plus the secure-storage data key the initializer
/// reads, so encrypted migration states can be seeded on disk.
class _RecoveryEnv {
  _RecoveryEnv(this.dir, this.cipher, this.originalKey);

  static const manifestName = 'sk_cipher_v1';
  static const dataKeyName = 'studyking_data_key_v1';
  static const _storage = HiveInitializer.dataKeyStorage;

  final Directory dir;
  final HiveAesCipher cipher;
  final String? originalKey;

  static Future<_RecoveryEnv> create() async {
    final dir = await Directory.systemTemp.createTemp('hive_recovery_');
    Hive.init(dir.path);
    final key = Hive.generateSecureKey();
    final original = await _storage.read(key: dataKeyName);
    await _storage.write(key: dataKeyName, value: base64Encode(key));
    return _RecoveryEnv(dir, HiveAesCipher(key), original);
  }

  Future<void> dispose() async {
    await HiveInitializer.closeAll();
    if (originalKey == null) {
      await _storage.delete(key: dataKeyName);
    } else {
      await _storage.write(key: dataKeyName, value: originalKey);
    }
    await dir.delete(recursive: true);
  }

  Future<void> seedManifest(Map<String, int> entries) async {
    final manifest = await Hive.openBox<int>(
      manifestName,
      encryptionCipher: cipher,
    );
    await manifest.putAll(entries);
    await manifest.flush();
    await manifest.close();
  }

  Future<void> seedStaging(String name, Map<String, String> values) async {
    final staging = await Hive.openBox<List>(
      '${name}_sk_staging',
      encryptionCipher: cipher,
    );
    for (final entry in values.entries) {
      await staging.put(entry.key, [entry.value]);
    }
    await staging.flush();
    await staging.close();
  }
}

void main() {
  test(
    'phase 2 manifest, missing canonical box and staging: recovers, keeps staging',
    () async {
      final env = await _RecoveryEnv.create();
      addTearDown(env.dispose);
      await env.seedManifest({'sessions': 2});
      await env.seedStaging('sessions', {'s1': '{"id":"s1"}'});
      expect(await Hive.boxExists('sessions'), isFalse);

      final box = await HiveInitializer.box<String>('sessions');

      expect(box.get('s1'), '{"id":"s1"}');
      expect(
        await Hive.boxExists('sessions_sk_staging'),
        isTrue,
        reason: 'the last copy must survive the recovery run',
      );
      final manifest = Hive.box<int>(_RecoveryEnv.manifestName);
      expect(manifest.get('sessions'), 2);
    },
  );

  test(
    'phase 1 manifest: replaces the canonical box and finishes the migration',
    () async {
      final env = await _RecoveryEnv.create();
      addTearDown(env.dispose);
      await env.seedManifest({'sessions': 1});
      await env.seedStaging('sessions', {'s2': '{"id":"s2"}'});

      final box = await HiveInitializer.box<String>('sessions');

      expect(box.get('s2'), '{"id":"s2"}');
      expect(await Hive.boxExists('sessions_sk_staging'), isFalse);
      final manifest = Hive.box<int>(_RecoveryEnv.manifestName);
      expect(manifest.get('sessions'), 2);
    },
  );

  test(
    'phase 0 with a plaintext box and leftover staging: redos the copy',
    () async {
      final env = await _RecoveryEnv.create();
      addTearDown(env.dispose);
      final plain = await Hive.openBox<String>('sessions');
      await plain.put('legacy', '{"id":"legacy"}');
      await plain.close();
      await env.seedStaging('sessions', {'stale': '{"id":"stale"}'});

      final box = await HiveInitializer.box<String>('sessions');

      expect(box.get('legacy'), '{"id":"legacy"}');
      expect(box.get('stale'), isNull);
      expect(await Hive.boxExists('sessions_sk_staging'), isFalse);
      final manifest = Hive.box<int>(_RecoveryEnv.manifestName);
      expect(manifest.get('sessions'), 2);
    },
  );

  test(
    'phase 2 manifest with both boxes present: staging is cleaned up',
    () async {
      final env = await _RecoveryEnv.create();
      addTearDown(env.dispose);
      await env.seedManifest({'sessions': 2});
      final canonical = await Hive.openBox<String>(
        'sessions',
        encryptionCipher: env.cipher,
      );
      await canonical.put('kept', '{"id":"kept"}');
      await canonical.close();
      await env.seedStaging('sessions', {'stale': '{"id":"stale"}'});

      final box = await HiveInitializer.box<String>('sessions');

      expect(box.get('kept'), '{"id":"kept"}');
      expect(box.get('stale'), isNull);
      expect(await Hive.boxExists('sessions_sk_staging'), isFalse);
    },
  );
}
