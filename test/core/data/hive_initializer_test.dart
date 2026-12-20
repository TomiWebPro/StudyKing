import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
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
      store[key] = value;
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

    test(
      'a silently dropped migration write is caught by verification',
      () async {
        final data = FakeSecureStorage()..dropWrites = true;
        final legacy = FakeSecureStorage({_dataKeyName: 'legacy-key'});

        await expectLater(
          HiveInitializer.readDataKeyForTest(
            dataKeyStorage: data,
            legacyDataKeyStorage: legacy,
          ),
          throwsA(
            isA<HiveKeyUnavailableException>().having(
              (e) => e.kind,
              'kind',
              HiveKeyFailureKind.unwritable,
            ),
          ),
        );
        // The legacy copy must survive a failed migration.
        expect(legacy.store[_dataKeyName], 'legacy-key');
      },
    );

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
}
