import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';

import '../../helpers/hive_test_utils.dart';

/// Hand-written in-memory storage with switchable failures, following the
/// fakes used by the secure-storage service tests.
class FakeSecureStorage extends FlutterSecureStorage {
  FakeSecureStorage([Map<String, String>? initial]) : store = {...?initial};

  final Map<String, String> store;

  /// Number of upcoming delete calls that throw instead of deleting.
  int deleteFailures = 0;

  /// Number of upcoming write calls that throw.
  int writeFailures = 0;

  /// When true, writes are silently ignored (verification must catch it).
  bool dropWrites = false;

  /// When true, writes store a different value than requested, as a storage
  /// backend that mangles the payload would (verification must catch it).
  bool corruptWrites = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store[key];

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
    if (writeFailures > 0) {
      writeFailures--;
      throw Exception('write failed');
    }
    if (dropWrites) return;
    if (value != null) {
      store[key] = corruptWrites ? 'mangled-$value' : value;
    } else {
      store.remove(key);
    }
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
    if (deleteFailures > 0) {
      deleteFailures--;
      throw Exception('delete failed');
    }
    store.remove(key);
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
  }) async => store.containsKey(key);

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => Map.of(store);
}

const _dataKeyName = 'studyking_data_key_v1';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await HiveTestHelper.setUpHive();
    await HiveInitializer.initialize();
  });

  tearDownAll(() async {
    // Closes every box opened by HiveInitializer.initialize() and deletes
    // the temporary Hive directory.
    await HiveTestHelper.tearDownHive();
  });

  group('HiveInitializer', () {
    test('initialize opens all expected boxes', () {
      expect(Hive.isBoxOpen('question_evaluations'), isTrue);
      expect(Hive.isBoxOpen('mastery_states'), isTrue);
      expect(Hive.isBoxOpen('question_mastery_states'), isTrue);
      expect(Hive.isBoxOpen('topic_dependencies'), isTrue);
      expect(Hive.isBoxOpen('learning_plans'), isTrue);
      expect(Hive.isBoxOpen('subjects'), isTrue);
      expect(Hive.isBoxOpen('topics'), isTrue);
      expect(Hive.isBoxOpen('questions'), isTrue);
      expect(Hive.isBoxOpen('answers'), isTrue);
      expect(Hive.isBoxOpen('sources'), isTrue);
      expect(Hive.isBoxOpen('attempts'), isTrue);
      expect(Hive.isBoxOpen('lessons'), isTrue);
      expect(Hive.isBoxOpen('sessions'), isTrue);
      expect(Hive.isBoxOpen('progress'), isTrue);
      expect(Hive.isBoxOpen('tasks'), isTrue);
      expect(Hive.isBoxOpen('conversations'), isTrue);
      expect(Hive.isBoxOpen('tutor_sessions'), isTrue);
      expect(Hive.isBoxOpen('plan_adherence_metrics'), isTrue);
      expect(Hive.isBoxOpen('mastery_improvement_metrics'), isTrue);
    });

    test('initialize registers adapters', () {
      expect(Hive.isAdapterRegistered(24), isTrue);
      expect(Hive.isAdapterRegistered(14), isTrue);
      expect(Hive.isAdapterRegistered(16), isTrue);
      expect(Hive.isAdapterRegistered(17), isTrue);
      expect(Hive.isAdapterRegistered(18), isTrue);
      expect(Hive.isAdapterRegistered(19), isTrue);
      expect(Hive.isAdapterRegistered(12), isTrue);
      expect(Hive.isAdapterRegistered(27), isTrue);
      expect(Hive.isAdapterRegistered(28), isTrue);
      expect(Hive.isAdapterRegistered(30), isTrue);
      expect(Hive.isAdapterRegistered(31), isTrue);
    });

    test(
      'can re-initialize without error when adapters already registered',
      () async {
        await expectLater(HiveInitializer.initialize(), completes);
      },
    );
  });

  group('data key migration (#3517)', () {
    test(
      'a failed legacy delete does not abort and is retried later',
      () async {
        final data = FakeSecureStorage();
        final legacy = FakeSecureStorage({_dataKeyName: 'legacy-key'})
          ..deleteFailures = 1;

        final first = await HiveInitializer.readDataKeyForTest(
          dataKeyStorage: data,
          legacyDataKeyStorage: legacy,
        );
        expect(first, 'legacy-key');
        expect(data.store[_dataKeyName], 'legacy-key');
        // Delete failed once: the legacy copy is still there.
        expect(legacy.store[_dataKeyName], 'legacy-key');

        final second = await HiveInitializer.readDataKeyForTest(
          dataKeyStorage: data,
          legacyDataKeyStorage: legacy,
        );
        expect(second, 'legacy-key');
        // The next read retried the cleanup and removed the legacy copy.
        expect(legacy.store, isEmpty);
      },
    );

    test('no retry cleanup where both storages share one entry', () async {
      // On non-Android platforms the "legacy" instance addresses the same
      // entry as the isolated one; deleting it would delete the live key.
      final shared = FakeSecureStorage({_dataKeyName: 'live-key'});

      final result = await HiveInitializer.readDataKeyForTest(
        dataKeyStorage: shared,
        legacyDataKeyStorage: shared,
        retryLegacyCleanup: false,
      );
      expect(result, 'live-key');
      expect(shared.store[_dataKeyName], 'live-key');
    });

    test('a failing migration write still aborts startup', () async {
      final data = FakeSecureStorage()..writeFailures = 1;
      final legacy = FakeSecureStorage({_dataKeyName: 'legacy-key'});

      await expectLater(
        HiveInitializer.readDataKeyForTest(
          dataKeyStorage: data,
          legacyDataKeyStorage: legacy,
        ),
        throwsA(isA<HiveKeyUnavailableException>()),
      );
    });

    test('a mangled migration write is dropped, the legacy key kept', () async {
      // Verification catches a copy that does not match. Keeping the bad copy
      // would make the next launch trust a key that cannot open the data, so
      // it is deleted and the known-good legacy key survives for the retry
      // (#4009).
      final data = FakeSecureStorage()..corruptWrites = true;
      final legacy = FakeSecureStorage({_dataKeyName: 'legacy-key'});

      final result = await HiveInitializer.readDataKeyForTest(
        dataKeyStorage: data,
        legacyDataKeyStorage: legacy,
      );

      expect(result, 'legacy-key');
      expect(data.store, isEmpty);
      expect(legacy.store[_dataKeyName], 'legacy-key');
    });

    test(
      'no legacy key returns null without touching isolated storage',
      () async {
        final data = FakeSecureStorage();
        final legacy = FakeSecureStorage();

        final result = await HiveInitializer.readDataKeyForTest(
          dataKeyStorage: data,
          legacyDataKeyStorage: legacy,
        );
        expect(result, isNull);
        expect(data.store, isEmpty);
      },
    );
  });

  group('openIsolatedlyAndMigrate (#976)', () {
    test('one throwing box open still runs migrations for healthy boxes', () async {
      final opened = <String>[];
      Set<String>? failedSeenByMigration;
      final opens = <String, Future<dynamic> Function()>{
        'healthy_box': () async => opened.add('healthy_box'),
        'broken_box': () async => throw StateError('cannot open broken_box'),
        'other_healthy': () async => opened.add('other_healthy'),
      };

      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (failed) async => failedSeenByMigration = failed,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('broken_box'),
          ),
        ),
      );
      expect(opened, containsAll(<String>['healthy_box', 'other_healthy']));
      expect(failedSeenByMigration, {'broken_box'});
    });

    test('all failures are collected, not just the first', () async {
      final opens = <String, Future<dynamic> Function()>{
        'bad_one': () async => throw StateError('bad_one failed'),
        'bad_two': () async => throw StateError('bad_two failed'),
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(opens, migrate: (_) async {}),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('bad_one'), contains('bad_two')),
          ),
        ),
      );
    });

    test('completes when every box opens and migrations succeed', () async {
      Set<String>? failedSeenByMigration;
      var migrated = false;
      final opens = <String, Future<dynamic> Function()>{
        'box_a': () async => 'a',
        'box_b': () async => 'b',
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (failed) async {
            failedSeenByMigration = failed;
            migrated = true;
          },
        ),
        completes,
      );
      expect(migrated, isTrue);
      expect(failedSeenByMigration, isEmpty);
    });

    test('a throwing migration is surfaced as initialization failure', () async {
      final opens = <String, Future<dynamic> Function()>{
        'box_a': () async => 'a',
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (_) async => throw StateError('migration blew up'),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('migrations failed'),
          ),
        ),
      );
    });

    test('a key-vault failure wins over the aggregated error', () async {
      // The startup error screen keys its retry copy off the key-vault
      // exception, so it must not be buried in the aggregated StateError
      // (#1698/#787), even when another box and the migration also failed.
      final opens = <String, Future<dynamic> Function()>{
        'key_vault': () async =>
            throw const HiveKeyUnavailableException.missingKey(),
        'broken': () async => throw StateError('broken box'),
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (_) async => throw StateError('migration failed'),
        ),
        throwsA(isA<HiveKeyUnavailableException>()),
      );
    });

    test('a downgrade migration error keeps its user-facing type', () async {
      // The startup error screen explains a downgrade only when the typed
      // exception survives (#2417), so it must not be buried in the
      // aggregated StateError.
      final opens = <String, Future<dynamic> Function()>{
        'box_a': () async => 'a',
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (_) async => throw const UnsupportedDatabaseVersionException(
            storedVersion: 99,
            supportedVersion: 42,
          ),
        ),
        throwsA(isA<UnsupportedDatabaseVersionException>()),
      );
    });

    test(
      'a downgrade error still wins over the aggregate when a box failed',
      () async {
        final opens = <String, Future<dynamic> Function()>{
          'broken': () async => throw StateError('broken box'),
        };
        await expectLater(
          HiveInitializer.openIsolatedlyAndMigrate(
            opens,
            migrate: (_) async =>
                throw const UnsupportedDatabaseVersionException(
                  storedVersion: 99,
                  supportedVersion: 42,
                ),
          ),
          throwsA(isA<UnsupportedDatabaseVersionException>()),
        );
      },
    );
  });

  group('migrateOpenedBoxes (#976)', () {
    test('a failed session box skips DatabaseMigration', () async {
      final versions = Hive.box<int>(HiveBoxNames.dbVersion);
      await versions.delete('version');

      await HiveInitializer.migrateOpenedBoxes({HiveBoxNames.sessions});

      expect(
        versions.get('version'),
        isNull,
        reason: 'runMigrations must not run while a session box is unavailable',
      );

      // With every box healthy the same call runs the migrations.
      await HiveInitializer.migrateOpenedBoxes({});
      expect(
        versions.get('version'),
        equals(DatabaseMigration.currentVersionNum),
      );
    });

    test('a failed lesson-recap box skips the recaps45 marker', () async {
      final versions = Hive.box<int>(HiveBoxNames.dbVersion);
      await versions.delete('recaps45');

      await HiveInitializer.migrateOpenedBoxes({HiveBoxNames.lessonRecaps});

      expect(
        versions.get('recaps45'),
        isNull,
        reason: 'the rewrite marker must not claim a skipped rewrite',
      );

      await HiveInitializer.migrateOpenedBoxes({});
      expect(versions.get('recaps45'), equals(1));
    });
  });
}
