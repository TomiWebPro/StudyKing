import 'dart:async';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/data/storage_key.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as path;
import 'package:studyking/core/data/adapters/learning_preference_adapter.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/dashboard/data/adapters/badge_adapter.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/features/practice/data/adapters/mastery_improvement_adapter.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/features/practice/data/adapters/mastery_state_adapter.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/planner/data/adapters/student_availability_adapter.dart';
import 'package:studyking/features/planner/data/adapters/personal_learning_plan_adapter.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/sessions/services/session_migration_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';

/// Wraps a real [RestoreTarget] but throws on write, simulating a disk or
/// Hive failure mid-restore.
class _ThrowingRestoreTarget implements RestoreTarget {
  @override
  Future<void> flush() async {}

  _ThrowingRestoreTarget(this.inner);

  final RestoreTarget inner;

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => inner.readAll();

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) =>
      throw StateError('injected write failure');

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) => inner.deleteKeys(keys);
}

/// Wraps a real [RestoreTarget] but fails the first clear (i.e. the first
/// [deleteKeys] call), simulating a box that throws mid-clear. Later calls
/// (the rollback) go through.
class _ThrowingClearTarget implements RestoreTarget {
  @override
  Future<void> flush() async {}

  _ThrowingClearTarget(this.inner);

  final RestoreTarget inner;
  bool _failed = false;

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => inner.readAll();

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) =>
      inner.writeAll(records);

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) {
    if (!_failed) {
      _failed = true;
      throw StateError('injected clear failure');
    }
    return inner.deleteKeys(keys);
  }
}

/// Wraps a real [RestoreTarget] whose clear and rollback both fail, so the
/// box is genuinely unrecoverable.
class _UnrecoverableClearTarget implements RestoreTarget {
  @override
  Future<void> flush() async {}

  _UnrecoverableClearTarget(this.inner);

  final RestoreTarget inner;

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => inner.readAll();

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) async =>
      throw StateError('injected rollback failure');

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) async =>
      throw StateError('injected clear failure');
}

class _FailingRestoreService extends DataBackupService {
  _FailingRestoreService(this.failBox);

  final String failBox;

  @override
  RestoreTarget openRestoreTarget(String name) {
    final target = super.openRestoreTarget(name);
    return name == failBox ? _ThrowingRestoreTarget(target) : target;
  }
}

/// Simulates a filesystem permission error when the auto-backup file is
/// deleted, without depending on directory permissions in the test.
class _FailingDeleteBackupService extends DataBackupService {
  @override
  Future<void> deleteBackupFile(File file) async {
    throw FileSystemException('permission denied', file.path);
  }
}

class _FailingClearService extends DataBackupService {
  _FailingClearService(
    this.failBox, {
    this.unrecoverable = false,
    this.throwOnRead = false,
  });

  final String failBox;
  final bool unrecoverable;
  final bool throwOnRead;

  @override
  RestoreTarget openRestoreTarget(String name) {
    final target = super.openRestoreTarget(name);
    if (name != failBox) return target;
    if (throwOnRead) return _ThrowingReadTarget(target);
    return unrecoverable
        ? _UnrecoverableClearTarget(target)
        : _ThrowingClearTarget(target);
  }
}

/// Wraps a real [RestoreTarget] whose writes wait for [gate], so a test can
/// start a second restore while the first one is still running.
class _GatedRestoreTarget implements RestoreTarget {
  @override
  Future<void> flush() async {}

  _GatedRestoreTarget(this.inner, this.gate);

  final RestoreTarget inner;
  final Future<void> gate;

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => inner.readAll();

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) async {
    await gate;
    await inner.writeAll(records);
  }

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) => inner.deleteKeys(keys);
}

/// Journal store whose write always fails, simulating a full disk while the
/// restore journal is persisted.
class _FailingJournalStore implements RestoreJournalStore {
  @override
  bool get isAvailable => true;

  @override
  Object? read() => null;

  @override
  Future<void> write(Map<String, dynamic> journal) async =>
      throw StateError('injected journal failure');

  @override
  Future<void> delete() async {}
}

class _JournalFailService extends DataBackupService {
  @override
  RestoreJournalStore openRestoreJournalStore() => _FailingJournalStore();
}

/// Probes, on every target write, whether the restore journal already exists:
/// the journal must be durable before the first box is touched (#3929).
class _JournalProbeTarget implements RestoreTarget {
  @override
  Future<void> flush() async {}

  _JournalProbeTarget(this.inner, this.onWrite);

  final RestoreTarget inner;
  final void Function() onWrite;

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => inner.readAll();

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) {
    onWrite();
    return inner.writeAll(records);
  }

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) => inner.deleteKeys(keys);
}

/// Wraps a real [RestoreTarget] but throws on read, simulating a failure
/// while snapshotting boxes before any clear runs.
class _ThrowingReadTarget implements RestoreTarget {
  @override
  Future<void> flush() async {}

  _ThrowingReadTarget(this.inner);

  final RestoreTarget inner;

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => throw StateError('injected read failure');

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) =>
      inner.writeAll(records);

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) => inner.deleteKeys(keys);
}

class _GatedRestoreService extends DataBackupService {
  _GatedRestoreService(this.gate);

  final Future<void> gate;

  @override
  RestoreTarget openRestoreTarget(String name) =>
      _GatedRestoreTarget(super.openRestoreTarget(name), gate);
}

/// Throws on snapshot read for one box, before any clear has run.
class _FailingReadService extends DataBackupService {
  _FailingReadService(this.failBox);

  final String failBox;

  @override
  RestoreTarget openRestoreTarget(String name) {
    final target = super.openRestoreTarget(name);
    return name == failBox ? _ThrowingReadTarget(target) : target;
  }
}

/// Wraps a real [RestoreTarget] and simulates a concurrent async writer: once
/// the restore has written, an extra key exists in the box that is not part
/// of the backup. Later writes (rollback) do not re-add it.
class _ConcurrentWriterRestoreTarget implements RestoreTarget {
  @override
  Future<void> flush() async {}

  _ConcurrentWriterRestoreTarget(this.inner);

  final RestoreTarget inner;
  bool _injected = false;

  static const concurrentKey = 'concurrent-write';
  static const concurrentValue = 'written-while-restoring';

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => inner.readAll();

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) async {
    await inner.writeAll(records);
    if (_injected) return;
    _injected = true;
    // Another async writer (auto-backup, usage meter, ...) lands mid-restore.
    await inner.writeAll({concurrentKey: concurrentValue});
  }

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) => inner.deleteKeys(keys);
}

/// Restore service whose [concurrentBox] receives a concurrent write while the
/// restore is in flight and whose [failBox] (when set) fails its write.
class _ConcurrentAndFailingRestoreService extends DataBackupService {
  _ConcurrentAndFailingRestoreService({
    required this.concurrentBox,
    this.failBox,
  });

  final String concurrentBox;
  final String? failBox;

  @override
  RestoreTarget openRestoreTarget(String name) {
    final target = super.openRestoreTarget(name);
    if (name == failBox) return _ThrowingRestoreTarget(target);
    if (name == concurrentBox) return _ConcurrentWriterRestoreTarget(target);
    return target;
  }
}

class _ProbeService extends DataBackupService {
  _ProbeService(this.journalSeenAtWrite);

  final List<bool> journalSeenAtWrite;

  @override
  RestoreTarget openRestoreTarget(String name) {
    final target = super.openRestoreTarget(name);
    return _JournalProbeTarget(target, () {
      final journal = Hive.isBoxOpen(HiveBoxNames.restoreJournal)
          ? Hive.box(HiveBoxNames.restoreJournal)
                .get(DataBackupService.restoreJournalKey)
          : null;
      journalSeenAtWrite.add(journal != null);
    });
  }
}

/// Counts target opens so a clean launch can be proven not to touch boxes.
class _CountingRestoreService extends DataBackupService {
  int targetOpens = 0;

  @override
  RestoreTarget openRestoreTarget(String name) {
    targetOpens++;
    return super.openRestoreTarget(name);
  }
}

class _FlushCountingTarget implements RestoreTarget {
  _FlushCountingTarget(this.inner, this.onFlush);

  final RestoreTarget inner;
  final void Function() onFlush;

  @override
  bool accepts(Object? key, Object? value) => inner.accepts(key, value);

  @override
  bool containsKey(Object? key) => inner.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() => inner.readAll();

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) =>
      inner.writeAll(records);

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) => inner.deleteKeys(keys);

  @override
  Future<void> flush() async {
    await inner.flush();
    onFlush();
  }
}

class _FlushCountingService extends DataBackupService {
  final flushed = <String>{};

  @override
  RestoreTarget openRestoreTarget(String name) => _FlushCountingTarget(
    super.openRestoreTarget(name),
    () => flushed.add(name),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Expected plugin: path_provider ^2.0 (channel: plugins.flutter.io/path_provider)
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'studyking_backup_test_',
    );
    tempDir = directory;
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (MethodCall methodCall) async {
          if (methodCall.method == 'getTemporaryDirectory') {
            return directory.path;
          }
          if (methodCall.method == 'getApplicationDocumentsDirectory') {
            final docs = Directory(path.join(directory.path, 'documents'));
            await docs.create();
            return docs.path;
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
  });

  String readBackupFile(String path) {
    if (path.endsWith('.skbak')) {
      final bytes = File(path).readAsBytesSync();
      final decompressed = GZipDecoder().decodeBytes(bytes);
      return utf8.decode(decompressed);
    }
    return File(path).readAsStringSync();
  }

  group('DataBackupService', () {
    late DataBackupService service;

    setUp(() {
      service = DataBackupService();
    });

    group('exportAllData', () {
      test('exports data to a file successfully', () async {
        final boxData = {
          'attempts': [
            {'id': 'a1', 'score': 85},
            {'id': 'a2', 'score': 92},
          ],
          'notes': [
            {'title': 'Note 1', 'content': 'Hello'},
          ],
        };

        final result = await service.exportAllData(
          boxData: boxData,
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, isA<String>());
        expect((result.data as String).endsWith('.json'), isTrue);
      });

      test('exported file contains valid JSON with all data', () async {
        final boxData = {
          'sessions': [
            {'id': 's1', 'duration': 3600},
          ],
        };

        final result = await service.exportAllData(
          boxData: boxData,
          compress: false,
        );
        final filePath = result.data!;
        final file = File(filePath);
        expect(await file.exists(), isTrue);

        final content = await file.readAsString();
        final decoded = jsonDecode(content) as Map<String, dynamic>;

        expect(decoded['version'], equals(1));
        expect(decoded['exportedAt'], isA<String>());
        expect(decoded['boxes'], isA<Map>());
        final boxes = decoded['boxes'] as Map;
        expect(boxes['sessions'], isA<List>());
      });

      test('accepts custom filename', () async {
        final result = await service.exportAllData(
          boxData: {},
          filename: 'my_custom_backup',
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('my_custom_backup'));
      });

      test('exports empty box data', () async {
        final result = await service.exportAllData(
          boxData: {},
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        final filePath = result.data!;
        final file = File(filePath);
        final content = await file.readAsString();
        final decoded = jsonDecode(content) as Map<String, dynamic>;
        final boxes = decoded['boxes'] as Map;
        expect(boxes, isEmpty);
      });

      test('exports multiple boxes', () async {
        final boxData = {
          'box1': [
            {'k': 'v1'},
          ],
          'box2': [
            {'k': 'v2'},
          ],
          'box3': [
            {'k': 'v3'},
          ],
        };

        final result = await service.exportAllData(
          boxData: boxData,
          compress: false,
        );
        expect(result.isSuccess, isTrue);

        final content = await File(result.data!).readAsString();
        final decoded = jsonDecode(content) as Map<String, dynamic>;
        final boxes = decoded['boxes'] as Map;
        expect(boxes.length, equals(3));
      });

      test('export with persistent outputDir succeeds', () async {
        final result = await service.exportAllData(
          boxData: {
            'test': [
              {'k': 'v'},
            ],
          },
          outputDir: BackupDirectory.persistent,
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, isA<String>());
      });

      test(
        'writes to the directory requested by BackupDirectory (#2083)',
        () async {
          final temporary = await service.exportAllData(
            boxData: {},
            filename: 'temp_export',
            compress: false,
          );
          final persistent = await service.exportAllData(
            boxData: {},
            filename: 'persistent_export',
            outputDir: BackupDirectory.persistent,
            compress: false,
          );

          expect(temporary.isSuccess, isTrue);
          expect(persistent.isSuccess, isTrue);
          expect(temporary.data, startsWith(tempDir.path));
          expect(
            persistent.data,
            startsWith(path.join(tempDir.path, 'documents')),
          );
        },
      );
      test('a second service preserves an in-flight backup (#3571)', () async {
        // Encryption runs in an isolate after the staging directory is created.
        final first = service.exportAllData(
          boxData: {'first': [{'id': 1}]},
          encryptionPassword: 'test-password',
        );
        final staging = await Stream.periodic(const Duration(milliseconds: 1))
            .asyncMap((_) => tempDir.list().where((entry) =>
                path.basename(entry.path).startsWith('.studyking-backup-'))
                .toList())
            .firstWhere((entries) => entries.isNotEmpty)
            .timeout(const Duration(seconds: 10));

        final second = DataBackupService().exportAllData(
          boxData: {'second': [{'id': 2}]},
        );
        final results = await Future.wait([first, second]);
        for (final result in results) {
          expect(result.isSuccess, isTrue, reason: result.error);
        }
        expect(await staging.single.exists(), isFalse);
        expect(readBackupFile(results.last.data!), contains('second'));
        expect(await File(path.join(tempDir.path, 'studyking_backup.1.skbak'))
            .exists(), isTrue);
      });


      test(
        'sweeps stale staging directories from a killed export (#1610)',
        () async {
          final stale = Directory(
            path.join(tempDir.path, '.studyking-backup-killed'),
          );
          await stale.create();
          await File(
            path.join(stale.path, 'backup'),
          ).writeAsString('{"plaintext":true}');
          final unrelated = Directory(path.join(tempDir.path, 'unrelated'));
          await unrelated.create();

          final result = await service.exportAllData(
            boxData: {
              'test': [
                {'k': 'v'},
              ],
            },
            compress: false,
          );

          expect(result.isSuccess, isTrue);
          expect(await stale.exists(), isFalse);
          expect(
            await unrelated.exists(),
            isTrue,
            reason: 'only .studyking-backup-* entries are staging leftovers',
          );
        },
      );

      test('export with custom filename includes the name', () async {
        final result = await service.exportAllData(
          boxData: {
            'test': [
              {'k': 'v'},
            ],
          },
          filename: 'custom_name',
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('custom_name'));
      });

      test('newly exported archive is owner-only on POSIX', () async {
        final result = await service.exportAllData(
          boxData: {
            'settings': [
              {'themeMode': 0},
            ],
          },
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        final permissions = File(result.data!).statSync().mode & 0x1FF;
        expect(
          permissions,
          equals(0x180),
          reason: 'archive must be 0600 (owner read/write only), not world-readable',
        );
      }, skip: Platform.isWindows ? 'POSIX permissions do not exist on Windows' : false);

      test(
        'staging archive is already owner-only before it is published',
        () async {
          File? stagingFile;
          int? stagingMode;
          service.onStagingFileReady = (file) async {
            stagingFile = file;
            stagingMode = file.statSync().mode & 0x1FF;
          };
          addTearDown(() => service.onStagingFileReady = null);

          final result = await service.exportAllData(
            boxData: {
              'settings': [
                {'themeMode': 0},
              ],
            },
            compress: false,
          );

          expect(result.isSuccess, isTrue);
          expect(
            stagingFile,
            isNotNull,
            reason: 'the publish hook must run on every export',
          );
          expect(
            path.basename(stagingFile!.parent.path),
            startsWith('.studyking-backup-'),
            reason:
                'the mode must be restricted while still in the private '
                'staging directory, before the rename into the shared one',
          );
          expect(
            stagingMode,
            equals(0x180),
            reason: 'the archive must never be published as 0664 (#2379)',
          );
        },
        skip: Platform.isWindows
            ? 'POSIX permissions do not exist on Windows'
            : false,
      );
    });

    group('exportSingleBox', () {
      test('exports single box data', () async {
        final records = [
          {'id': 'r1', 'value': 10},
          {'id': 'r2', 'value': 20},
        ];

        final result = await service.exportSingleBox(
          boxName: 'practice',
          records: records,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('practice_backup'));
      });

      test('exported single box file contains valid structure', () async {
        final result = await service.exportSingleBox(
          boxName: 'testBox',
          records: [
            {'data': 'test'},
          ],
        );

        final content = readBackupFile(result.data!);
        final decoded = jsonDecode(content) as Map<String, dynamic>;
        final boxes = decoded['boxes'] as Map;
        expect(boxes.containsKey('testBox'), isTrue);
        final boxData = boxes['testBox'] as List;
        expect(boxData.length, equals(1));
      });
    });

    group('collectAllBoxData (#2210)', () {
      test(
        'reports unopened boxes instead of dropping them silently',
        () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await sessions.put('s1', 'value');

          final result = service.collectAllBoxData();

          expect(result.isSuccess, isTrue);
          final snapshot = result.data!;
          expect(snapshot.boxData[HiveBoxNames.sessions], hasLength(1));
          expect(snapshot.skippedBoxes, contains(HiveBoxNames.attempts));
          expect(snapshot.skippedBoxes, isNot(contains(HiveBoxNames.sessions)));
          expect(snapshot.isComplete, isFalse);
          expect(snapshot.hasUnreadableRecords, isFalse);
        },
      );

      test('is complete when every backup box is open', () async {
        for (final boxName in HiveBoxNames.allBackupBoxes) {
          await Hive.openBox(boxName);
        }

        final snapshot = service.collectAllBoxData();

        expect(snapshot.isSuccess, isTrue);
        expect(
          snapshot.data!.isComplete,
          isTrue,
          reason: 'skipped: ${snapshot.data!.skippedBoxes}',
        );
        expect(snapshot.data!.recordCount, 0);
      });

      test(
        'keeps every readable box when one record cannot be converted',
        () async {
          final sessions = await Hive.openBox(HiveBoxNames.sessions);
          final attempts = await Hive.openBox(HiveBoxNames.attempts);
          await sessions.put('good', 'value');
          // A Map with a non-String key cannot be converted to a backup record.
          await sessions.put('bad', {1: 'non-string key'});
          await attempts.put('a1', {'id': 'a1'});

          final result = service.collectAllBoxData();

          expect(result.isSuccess, isTrue);
          final snapshot = result.data!;
          expect(snapshot.boxData[HiveBoxNames.sessions], hasLength(1));
          expect(
            snapshot.boxData[HiveBoxNames.sessions]!.single['_backupKey'],
            'good',
          );
          expect(snapshot.boxData[HiveBoxNames.attempts], hasLength(1));
          expect(snapshot.unreadableRecords[HiveBoxNames.sessions], ['bad']);
          expect(snapshot.hasUnreadableRecords, isTrue);
          // Only the unopened boxes are skipped; the unreadable record does not
          // turn its readable box into a skipped one.
          expect(snapshot.skippedBoxes, isNot(contains(HiveBoxNames.sessions)));
        },
      );

      test(
        'skips a record whose stored value cannot be read as the box type',
        () async {
          final raw = await Hive.openBox(HiveBoxNames.sessions);
          await raw.put('good', 'value');
          await raw.put('bad', 123);
          await raw.close();
          // Reopening typed makes reading the int record throw, like a corrupt
          // record in a real typed box would.
          await Hive.openBox<String>(HiveBoxNames.sessions);

          final result = service.collectAllBoxData();

          expect(result.isSuccess, isTrue);
          final snapshot = result.data!;
          expect(snapshot.boxData[HiveBoxNames.sessions], hasLength(1));
          expect(
            snapshot.boxData[HiveBoxNames.sessions]!.single['_backupKey'],
            'good',
          );
          expect(snapshot.unreadableRecords[HiveBoxNames.sessions], ['bad']);
        },
      );
    });

    group('shareBackupFileAndCleanup (#921)', () {
      Future<File> exportHistory(BackupDirectory outputDir) async {
        late File newest;
        for (var i = 0; i < DataBackupService.backupRetentionCount; i++) {
          final exported = await service.exportAllData(
            outputDir: outputDir,
            boxData: {
              'attempts': [
                {'id': 'attempt-$i'},
              ],
            },
          );
          expect(exported.isSuccess, isTrue, reason: exported.error);
          newest = File(exported.data!);
        }
        return newest;
      }

      test(
        'failed share preserves history until a successful retry (#3518)',
        () async {
          final file = await exportHistory(BackupDirectory.temporary);
          final failed = await service.shareBackupFileAndCleanup(
            filePath: file.path,
            share: () async => Result.failure('share unavailable'),
          );
          expect(failed.isFailure, isTrue);
          expect(readBackupFile(file.path), contains('attempt-2'));
          for (final i in [1, 2]) {
            final older = path.join(tempDir.path, 'studyking_backup.$i.skbak');
            expect(readBackupFile(older), contains('attempt-${2 - i}'));
          }

          final retry = await service.shareBackupFileAndCleanup(
            filePath: file.path,
            share: () async => Result.success(ShareOutcome.shared),
          );
          expect(retry.isSuccess, isTrue);
          expect(
            await tempDir
                .list()
                .where(
                  (entry) =>
                      path.basename(entry.path).startsWith('studyking_backup'),
                )
                .toList(),
            isEmpty,
          );
        },
      );

      test(
        'sharing a persistent backup preserves the rotation (#3518)',
        () async {
          final file = await exportHistory(BackupDirectory.persistent);
          final result = await service.shareBackupFileAndCleanup(
            filePath: file.path,
            share: () async => Result.success(ShareOutcome.shared),
          );
          expect(result.isSuccess, isTrue);
          expect(readBackupFile(file.path), contains('attempt-2'));
          for (final i in [1, 2]) {
            final older = path.join(
              file.parent.path,
              'studyking_backup.$i.skbak',
            );
            expect(readBackupFile(older), contains('attempt-${2 - i}'));
          }
        },
      );

      test('deletes the temp backup file after a successful share', () async {
        final exported = await service.exportAllData(
          boxData: {
            'attempts': [
              {'id': 'a1'},
            ],
          },
        );
        expect(exported.isSuccess, isTrue);
        final file = File(exported.data!);
        expect(await file.exists(), isTrue);

        var shared = false;
        var presentDuringShare = false;
        final result = await service.shareBackupFileAndCleanup(
          filePath: file.path,
          share: () async {
            shared = true;
            presentDuringShare = await file.exists();
            return Result.success(ShareOutcome.shared);
          },
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.shared);
        expect(shared, isTrue);
        expect(presentDuringShare, isTrue);
        expect(
          await file.exists(),
          isFalse,
          reason:
              'no backup archive may remain in the temp directory '
              'after a successful share',
        );
      });

      test('reports a dismissed share sheet as dismissed (#1334)', () async {
        final exported = await service.exportAllData(
          boxData: {
            'attempts': [
              {'id': 'a1'},
            ],
          },
        );
        final file = File(exported.data!);

        final result = await service.shareBackupFileAndCleanup(
          filePath: file.path,
          share: () async => Result.success(ShareOutcome.dismissed),
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.dismissed);
        // The user chose not to share; the temp copy is still cleaned up.
        expect(await file.exists(), isFalse);
      });

      test('keeps the temp backup file when the share fails', () async {
        final exported = await service.exportAllData(
          boxData: {
            'attempts': [
              {'id': 'a1'},
            ],
          },
        );
        expect(exported.isSuccess, isTrue);
        final file = File(exported.data!);
        expect(await file.exists(), isTrue);

        final result = await service.shareBackupFileAndCleanup(
          filePath: file.path,
          share: () async => Result.failure('share unavailable'),
        );

        expect(result.isFailure, isTrue);
        expect(
          await file.exists(),
          isTrue,
          reason: 'a failed share keeps the file so the user can retry',
        );
      });
    });

    group('deleteAutoBackupFile (#2209)', () {
      Future<File> createBackupFile(String name) async {
        final dir = await Directory.systemTemp.createTemp('auto_backup_');
        addTearDown(() => dir.delete(recursive: true));
        final backup = File('${dir.path}/$name');
        await backup.writeAsString('{"boxes":{}}');
        return backup;
      }

      test('deletes the auto-backup file recorded in the settings box', () async {
        final settings = await Hive.openBox(HiveBoxNames.settings);
        final backup = await createBackupFile('studyking_backup.skbak');
        await settings.put('lastAutoBackupPath', backup.path);

        final result = await service.deleteAutoBackupFile();

        expect(result.isSuccess, isTrue);
        expect(await backup.exists(), isFalse,
            reason: 'the unencrypted auto-backup must not outlive '
                'account deletion');
      });

      test('is a no-op when no auto-backup path is recorded', () async {
        await Hive.openBox(HiveBoxNames.settings);

        final result = await service.deleteAutoBackupFile();

        expect(result.isSuccess, isTrue);
      });

      test('reports a failed delete instead of throwing', () async {
        final settings = await Hive.openBox(HiveBoxNames.settings);
        final backup = await createBackupFile('locked.skbak');
        await settings.put('lastAutoBackupPath', backup.path);

        final result = await _FailingDeleteBackupService().deleteAutoBackupFile();

        expect(result.isFailure, isTrue);
        expect(await backup.exists(), isTrue);
      });
    });

    group('authenticated backup', () {
      // Five key derivations of 600000 PBKDF2 rounds each can take more than
      // the default 30 s in a debug VM.
      test('requires a password and rejects modified ciphertext', () async {
        const name = 'encrypted-roundtrip';
        const password = 'correct password';
        final data = {
          'attempts': [
            {'id': 'a1'},
          ],
        };
        final first = await service.exportAllData(
          boxData: data,
          filename: name,
          encryptionPassword: password,
        );
        expect(first.error, isNull);
        final file = File(first.data!);
        final firstBytes = await file.readAsBytes();
        expect(
          (await service.restoreData(file.path)).failure?.code,
          DataFailureCode.backupPasswordRequired,
        );
        final restored = await service.restoreData(
          file.path,
          encryptionPassword: password,
        );
        expect(restored.error, isNull);
        expect(restored.data, data);

        final second = await service.exportAllData(
          boxData: data,
          filename: name,
          encryptionPassword: password,
        );
        expect(second.error, isNull);
        final secondBytes = await file.readAsBytes();
        expect(secondBytes, isNot(firstBytes));

        secondBytes[secondBytes.length - 1] ^= 1;
        await file.writeAsBytes(secondBytes);
        final corrupt = await service.restoreData(
          file.path,
          encryptionPassword: password,
        );
        expect(corrupt.failure?.code, DataFailureCode.backupDecryptionFailed);
      }, timeout: const Timeout(Duration(minutes: 3)));

      test(
        'does not silently write a plaintext password-protected backup',
        () async {
          final result = await service.exportAllData(
            boxData: {},
            compress: false,
            encryptionPassword: 'a password',
          );
          expect(result.isFailure, isTrue);
        },
      );

      test('verifies the staged encrypted payload before replacing the backup (#1387)',
          () async {
        const password = 'correct password';
        final json = jsonEncode({
          'version': 3,
          'exportedAt': '2026-12-17T00:00:00.000Z',
          'boxes': {
            'attempts': [
              {'id': 'a1'},
            ],
          },
        });
        final staged = DataBackupService.encryptWithKdfParams(
          Uint8List.fromList(GZipEncoder().encode(utf8.encode(json))!),
          password,
          kdfId: DataBackupService.kdfPbkdf2HmacSha256,
          iterations: 1000,
        );

        expect(
          DataBackupService.verifyStagedBackupPayload((staged, password, json)),
          isNull,
        );
        expect(
          DataBackupService.verifyStagedBackupPayload(
            (staged, 'wrong password', json),
          ),
          isNotNull,
          reason: 'a payload the entered password cannot decrypt must fail',
        );
        expect(
          DataBackupService.verifyStagedBackupPayload(
            (staged, password, jsonEncode({'version': 3})),
          ),
          isNotNull,
          reason: 'a payload that decrypts to different data must fail',
        );
      });

      Future<File> writeEncryptedBackup(Uint8List bytes) async {
        final file = File(
          path.join(
            Directory.systemTemp.path,
            'kdf_params_${DateTime.now().microsecondsSinceEpoch}.skbak',
          ),
        );
        addTearDown(() async {
          if (await file.exists()) await file.delete();
        });
        await file.writeAsBytes(bytes);
        return file;
      }

      Uint8List gzippedBackup(Map<String, dynamic> boxes) {
        final json = jsonEncode({
          'version': 3,
          'exportedAt': DateTime.now().toIso8601String(),
          'boxes': boxes,
        });
        return Uint8List.fromList(GZipEncoder().encode(utf8.encode(json))!);
      }

      test(
        'decrypts a file whose header declares a non-default iteration count (#1486)',
        () async {
          const password = 'correct password';
          // 1000 iterations is far below the 600000 default: only a reader
          // that honours the header value can derive the key.
          final bytes = DataBackupService.encryptWithKdfParams(
            gzippedBackup({
              'attempts': [
                {'id': 'a1'},
              ],
            }),
            password,
            kdfId: DataBackupService.kdfPbkdf2HmacSha256,
            iterations: 1000,
          );
          final file = await writeEncryptedBackup(bytes);

          final restored = await service.restoreData(
            file.path,
            encryptionPassword: password,
          );

          expect(restored.error, isNull);
          expect(restored.data!['attempts'], [
            {'id': 'a1'},
          ]);
        },
      );

      test(
        'still decrypts legacy SKB3 files that record no KDF parameters (#1486)',
        () async {
          const password = 'correct password';
          final skb4 = DataBackupService.encryptWithKdfParams(
            gzippedBackup({
              'attempts': [
                {'id': 'a1'},
              ],
            }),
            password,
            kdfId: DataBackupService.kdfPbkdf2HmacSha256,
            iterations: 600000,
          );
          // Rebuild the pre-#1486 layout: same salt/nonce/ciphertext under the
          // SKB3 magic without the KDF fields. SKB3 implied 600000 iterations,
          // so the derived key matches and only the fallback path can read it.
          const kdfHeaderLength = 4 + 1 + 4;
          final skb3 = Uint8List.fromList([
            0x53, 0x4b, 0x42, 0x33, // SKB3
            ...skb4.sublist(kdfHeaderLength),
          ]);
          final file = await writeEncryptedBackup(skb3);

          final restored = await service.restoreData(
            file.path,
            encryptionPassword: password,
          );

          expect(restored.error, isNull);
          expect(restored.data!['attempts'], [
            {'id': 'a1'},
          ]);
        },
      );

      test('rejects a header with an unknown KDF id (#1486)', () async {
        const password = 'correct password';
        final bytes = DataBackupService.encryptWithKdfParams(
          gzippedBackup({}),
          password,
          kdfId: DataBackupService.kdfPbkdf2HmacSha256,
          iterations: 600000,
        );
        bytes[4] = 99; // kdf id byte
        final file = await writeEncryptedBackup(bytes);

        final restored = await service.restoreData(
          file.path,
          encryptionPassword: password,
        );

        expect(restored.failure?.code, DataFailureCode.backupDecryptionFailed);
      });
    });

    group('legacy CBC backups (#570)', () {
      Future<File> writeSkbak(Uint8List bytes) async {
        final file = File(
          path.join(
            Directory.systemTemp.path,
            'legacy_cbc_${DateTime.now().microsecondsSinceEpoch}.skbak',
          ),
        );
        addTearDown(() async {
          if (await file.exists()) await file.delete();
        });
        await file.writeAsBytes(bytes);
        return file;
      }

      Map<String, dynamic> envelope(Map<String, dynamic> boxes) => {
        'version': 2,
        'exportedAt': DateTime.now().toIso8601String(),
        'boxes': boxes,
      };

      Uint8List gzipped(Map<String, dynamic> payload) => Uint8List.fromList(
        GZipEncoder().encode(utf8.encode(jsonEncode(payload)))!,
      );

      /// The pre-SKB layout: AES-CBC over the gzipped payload, keyed by the
      /// password hash and prefixed with a random IV.
      Uint8List legacyCbc(
        Map<String, dynamic> payload,
        String password, {
        List<int> ivPrefix = const [],
      }) {
        final ivBytes = Uint8List(16)..setRange(0, ivPrefix.length, ivPrefix);
        final key = encrypt.Key.fromUtf8(
          sha256.convert(utf8.encode(password)).toString().substring(0, 32),
        );
        final encrypted = encrypt.Encrypter(
          encrypt.AES(key, mode: encrypt.AESMode.cbc),
        ).encryptBytes(gzipped(payload), iv: encrypt.IV(ivBytes));
        return Uint8List.fromList([...ivBytes, ...encrypted.bytes]);
      }

      test(
        'restores a legacy CBC backup whose IV starts with the gzip magic',
        () async {
          final file = await writeSkbak(
            legacyCbc(
              envelope({
                'attempts': [
                  {'id': 'a1'},
                ],
              }),
              'secret',
              ivPrefix: [0x1f, 0x8b],
            ),
          );

          // The IV must not decide that this is plain gzip.
          expect(
            (await service.restoreData(file.path)).error,
            DataBackupService.passwordRequired,
          );
          final restored = await service.restoreData(
            file.path,
            encryptionPassword: 'secret',
          );
          expect(restored.error, isNull);
          expect(restored.data!['attempts'], [
            {'id': 'a1'},
          ]);
        },
      );

      test('still restores a plain gzip backup without a password', () async {
        final file = await writeSkbak(
          gzipped(
            envelope({
              'attempts': [
                {'id': 'a1'},
              ],
            }),
          ),
        );

        final restored = await service.restoreData(file.path);

        expect(restored.error, isNull);
        expect(restored.data!['attempts'], [
          {'id': 'a1'},
        ]);
      });

      test('asks for a password for gzip of non-envelope JSON', () async {
        final file = await writeSkbak(gzipped({'hello': 'world'}));

        expect(
          (await service.restoreData(file.path)).error,
          DataBackupService.passwordRequired,
        );
        expect(
          (await service.restoreData(
            file.path,
            encryptionPassword: 'wrong',
          )).error,
          DataBackupService.decryptionFailed,
        );
      });

      test('rejects a legacy CBC backup with a wrong password', () async {
        final file = await writeSkbak(legacyCbc(envelope({}), 'secret'));

        final restored = await service.restoreData(
          file.path,
          encryptionPassword: 'wrong',
        );

        expect(restored.error, DataBackupService.decryptionFailed);
      });

      test(
        'rejects a decrypted payload that is not a legacy envelope',
        () async {
          final file = await writeSkbak(
            legacyCbc({'version': 3, 'boxes': <String, dynamic>{}}, 'secret'),
          );

          final restored = await service.restoreData(
            file.path,
            encryptionPassword: 'secret',
          );

          expect(restored.error, DataBackupService.decryptionFailed);
        },
      );
      test('refuses a legacy payload without exportedAt (#1428)', () async {
        final file = await writeSkbak(
          legacyCbc({'version': 2, 'boxes': <String, dynamic>{}}, 'secret'),
        );

        final restored = await service.restoreData(
          file.path,
          encryptionPassword: 'secret',
        );

        expect(restored.error, DataBackupService.decryptionFailed);
      });

      test(
        'refuses a legacy payload whose boxes are not record lists (#1428)',
        () async {
          final file = await writeSkbak(
            legacyCbc(envelope({'sessions': 'not-a-record-list'}), 'secret'),
          );

          final restored = await service.restoreData(
            file.path,
            encryptionPassword: 'secret',
          );

          expect(restored.error, DataBackupService.decryptionFailed);
        },
      );
    });

    group('applying backup records', () {
      for (final merge in [false, true]) {
        test('empty box round trip respects merge = $merge (#558)', () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          final snapshot = service.collectAllBoxData().data!;
          expect(snapshot.boxData[HiveBoxNames.sessions], isEmpty);
          expect(snapshot.boxData.containsKey(HiveBoxNames.attempts), isFalse);
          final file = await service.exportAllData(boxData: snapshot.boxData);
          await sessions.put(42, 'new');
          final restored = await service.restoreData(file.data!);
          final applied = await service.applyRestore(
            restored.data!, merge: merge, deserialize: (_, record) => record,
          );
          expect(applied.isSuccess, isTrue);
          expect(sessions.get(42), merge ? 'new' : null);
        });
      }

      test('round trips typed Hive boxes with their original keys', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put(42, '{"id":"session-1","duration":120}');
        final data = service.collectAllBoxData().data!.boxData;
        expect(data[HiveBoxNames.sessions], hasLength(1));

        final exported = await service.exportAllData(boxData: data);
        expect(exported.isSuccess, isTrue);
        await sessions.delete(42);
        final restored = await service.restoreData(exported.data!);
        expect(restored.isSuccess, isTrue);
        final applied = await service.applyRestore(
          restored.data!,
          merge: false,
          deserialize: (_, record) => record,
        );
        expect(applied.error, isNull);
        expect(sessions.get(42), '{"id":"session-1","duration":120}');
      });

      test(
        'round trips wellbeing reminders and the legacy profile language',
        () async {
          final settings = await Hive.openBox(HiveBoxNames.settings);
          final profile = await Hive.openBox(HiveBoxNames.profile);
          final reminders = [
            {'reminderType': 'bedtime', 'enabled': true, 'time': '22:00'},
            {
              'reminderType': 'study',
              'enabled': false,
              'time': '18:00',
              'note': 'exam week',
            },
          ];
          await settings.put(SettingsService.wellbeingRemindersKey, reminders);
          await profile.put('language', 'es');
          await profile.put('current_profile', 'student-1');

          final data = service.collectAllBoxData().data!.boxData;
          final exported = await service.exportAllData(boxData: data);
          expect(exported.isSuccess, isTrue);

          await settings.delete(SettingsService.wellbeingRemindersKey);
          await profile.delete('language');
          final restored = await service.restoreData(exported.data!);
          expect(restored.isSuccess, isTrue);
          final applied = await service.applyRestore(
            restored.data!,
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(applied.error, isNull, reason: '${applied.error}');
          expect(
            settings.get(SettingsService.wellbeingRemindersKey),
            reminders,
          );
          expect(profile.get('language'), 'es');
          expect(profile.get('current_profile'), 'student-1');
        },
      );

      test(
        'round trips mastery improvement metrics (#974 restore regression)',
        () async {
          if (!Hive.isAdapterRegistered(31)) {
            Hive.registerAdapter(MasteryImprovementMetricAdapter());
          }
          final metrics = await Hive.openBox<MasteryImprovementMetric>(
            HiveBoxNames.masteryImprovementMetrics,
          );
          final metric = MasteryImprovementMetric(
            date: DateTime.utc(2025, 1, 15, 12),
            studentId: 'stu1',
            topicId: 'topic1',
            previousAccuracy: 0.5,
            currentAccuracy: 0.8,
            accuracyDelta: 0.3,
            previousMasteryLevel: 0.4,
            currentMasteryLevel: 0.7,
            previousLevel: MasteryLevel.browsing,
            currentLevel: MasteryLevel.proficient,
            metadata: {'source': 'backup'},
          );
          await metrics.put('m1', metric);

          final data = service.collectAllBoxData().data!.boxData;
          expect(data[HiveBoxNames.masteryImprovementMetrics], hasLength(1));

          final exported = await service.exportAllData(boxData: data);
          expect(exported.isSuccess, isTrue);
          await metrics.clear();
          final restored = await service.restoreData(exported.data!);
          expect(restored.isSuccess, isTrue);
          // Mirrors SettingsScreen._deserializeRecord: previously this
          // returned the raw Map, which the typed box rejected in
          // applyRestore ('Invalid backup record in ...').
          final applied = await service.applyRestore(
            restored.data!,
            merge: false,
            deserialize: (boxName, record) =>
                boxName == HiveBoxNames.masteryImprovementMetrics
                ? MasteryImprovementMetric.fromJson(record)
                : record,
          );

          expect(applied.error, isNull);
          final restoredMetric = metrics.get('m1');
          expect(restoredMetric, isA<MasteryImprovementMetric>());
          expect(restoredMetric!.studentId, 'stu1');
          expect(restoredMetric.topicId, 'topic1');
          expect(restoredMetric.previousAccuracy, 0.5);
          expect(restoredMetric.currentAccuracy, 0.8);
          expect(restoredMetric.previousLevel, MasteryLevel.browsing);
          expect(restoredMetric.currentLevel, MasteryLevel.proficient);
          expect(restoredMetric.leveledUp, isTrue);
          expect(restoredMetric.metadata, {'source': 'backup'});
          expect(
            restoredMetric.date.millisecondsSinceEpoch,
            metric.date.millisecondsSinceEpoch,
          );
        },
      );

      test(
        'round trips DateTime values without turning them into strings',
        () async {
          final box = await Hive.openBox(HiveBoxNames.dashboardLayoutPrefs);
          final timestamp = DateTime.utc(2026, 1, 2, 3, 4, 5);
          await box.put('lastOpened', timestamp);

          final data = service.collectAllBoxData().data!.boxData;
          final record = data[HiveBoxNames.dashboardLayoutPrefs]!.single;
          expect(record['_backupValueType'], 'DateTime');

          await box.clear();
          final applied = await service.applyRestore(
            {
              HiveBoxNames.dashboardLayoutPrefs: [record],
            },
            merge: false,
            deserialize: (_, value) => value,
          );

          expect(applied.error, isNull);
          expect(box.get('lastOpened'), isA<DateTime>());
          expect(
            (box.get('lastOpened') as DateTime).millisecondsSinceEpoch,
            timestamp.millisecondsSinceEpoch,
          );
        },
      );

      test(
        'restores the usage meter aggregates beside its records',
        () async {
          final usageBox = await Hive.openBox(HiveBoxNames.llmUsageRecords);
          final meter = LlmUsageMeter();
          await meter.init();
          meter.recordUsage(
            id: 'usage-1',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 120,
            outputTokens: 30,
          );
          await meter.persistenceComplete;
          final lifetimeTokens = meter.getTotalTokens();
          final lifetimeCost = meter.getTotalCost();

          final data = service.collectAllBoxData().data!.boxData;
          expect(
            data[HiveBoxNames.llmUsageRecords]!.map((r) => r['_backupKey']),
            containsAll([
              'usage-1',
              LlmUsageMeter.lifetimeAggregatesKey,
              LlmUsageMeter.windowAggregatesKey,
            ]),
          );

          await usageBox.clear();
          final applied = await service.applyRestore(
            data,
            merge: false,
            deserialize: DataBackupService.decodeBackupRecord,
          );
          expect(applied.error, isNull, reason: '${applied.error}');
          expect(applied.data!.skippedRecords, 0);
          expect(
            usageBox.get(LlmUsageMeter.lifetimeAggregatesKey),
            isA<Map>(),
          );

          final reloaded = LlmUsageMeter();
          await reloaded.init();
          expect(reloaded.getTotalTokens(), lifetimeTokens);
          expect(reloaded.getTotalCost(), closeTo(lifetimeCost, 1e-12));
        },
      );

      test(
        'merge restore keeps the usage meter aggregates from the backup',
        () async {
          final usageBox = await Hive.openBox(HiveBoxNames.llmUsageRecords);
          final meter = LlmUsageMeter();
          await meter.init();
          meter.recordUsage(
            id: 'usage-1',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 120,
            outputTokens: 30,
          );
          await meter.persistenceComplete;
          final lifetimeTokens = meter.getTotalTokens();

          final data = service.collectAllBoxData().data!.boxData;
          // New device: the box is empty, so every backup entry is a
          // candidate write and none may be skipped as invalid.
          await usageBox.clear();
          final applied = await service.applyRestore(
            data,
            merge: true,
            deserialize: DataBackupService.decodeBackupRecord,
          );
          expect(applied.error, isNull, reason: '${applied.error}');
          expect(applied.data!.skippedRecords, 0);

          final reloaded = LlmUsageMeter();
          await reloaded.init();
          expect(reloaded.getTotalTokens(), lifetimeTokens);
        },
      );

      test('rejects a multi-byte String key over 255 bytes (#2389)', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put('existing', 'keep-me');
        // 100 UTF-16 code units pass a `key.length > 255` check, but Hive
        // stores the key length as a single byte of its UTF-8 byte length.
        final longKey = '漢' * 100;
        expect(longKey.length, 100);
        expect(utf8.encode(longKey).length, 300);

        final applied = await service.applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': longKey, '_backupValue': 'corrupt'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record,
        );

        expect(applied.isFailure, isTrue);
        expect(applied.failure?.params['box'], HiveBoxNames.sessions);
        expect(sessions.get('existing'), 'keep-me');
        expect(sessions.keys, isNot(contains(longKey)));
      });

      test(
        'restores a String key of exactly 255 ASCII bytes (#2389)',
        () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          final asciiKey = 'k' * 255;
          expect(utf8.encode(asciiKey).length, 255);

          final applied = await service.applyRestore(
            {
              HiveBoxNames.sessions: [
                {'_backupKey': asciiKey, '_backupValue': 'ok'},
              ],
            },
            merge: true,
            deserialize: (_, record) => record,
          );

          expect(applied.isSuccess, isTrue);
          expect(sessions.get(asciiKey), 'ok');
        },
      );

      test('skips legacy identity boxes instead of aborting (#2358)', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        final identity = await Hive.openBox(HiveBoxNames.studentId);
        await identity.put('id', 'device-student');

        final result = await service.applyRestore({
          HiveBoxNames.studentId: [
            {'_backupKey': 'id', '_backupValue': 'backup-student'},
          ],
          HiveBoxNames.dbVersion: [
            {'_backupKey': 'version', '_backupValue': 99},
          ],
          HiveBoxNames.sessions: [
            {'_backupKey': 's1', '_backupValue': 'restored'},
          ],
        }, merge: false, deserialize: (_, record) => record);

        expect(result.isSuccess, isTrue);
        expect(identity.get('id'), 'device-student',
            reason: 'the device student id stays authoritative');
        expect(sessions.get('s1'), 'restored');
        expect(result.data!.skippedRecords, 2,
            reason: 'legacy identity records are reported as skipped');
      });

      test('rejects a second restore while one is running (#2391)', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        final gate = Completer<void>();
        final gated = _GatedRestoreService(gate.future);

        final first = gated.applyRestore({
          HiveBoxNames.sessions: [
            {'_backupKey': 'first', '_backupValue': 'v1'},
          ],
        }, merge: false, deserialize: (_, record) => record);

        // The first restore holds the guard while its write is blocked.
        final second = await gated.applyRestore({
          HiveBoxNames.sessions: [
            {'_backupKey': 'second', '_backupValue': 'v2'},
          ],
        }, merge: false, deserialize: (_, record) => record);

        expect(second.isFailure, isTrue);
        expect(second.error, contains('already in progress'));

        gate.complete();
        expect((await first).isSuccess, isTrue);
        expect(sessions.get('first'), 'v1');
        expect(sessions.get('second'), isNull);

        // The guard is released once the first restore finishes.
        final third = await gated.applyRestore({
          HiveBoxNames.sessions: [
            {'_backupKey': 'third', '_backupValue': 'v3'},
          ],
        }, merge: false, deserialize: (_, record) => record);
        expect(third.isSuccess, isTrue);
        expect(sessions.get('third'), 'v3');
      });

      test(
        'uses the reconciled student key for restored learning preferences',
        () async {
          if (!Hive.isAdapterRegistered(43)) {
            Hive.registerAdapter(LearningPreferenceAdapter());
          }
          final preferences = await Hive.openBox<LearningPreference>(
            HiveBoxNames.learningPreferences,
          );
          final result = await service.applyRestore(
            {
              HiveBoxNames.learningPreferences: [
                {'_backupKey': 'old-student', 'studentId': 'current-student'},
              ],
            },
            merge: false,
            deserialize: (_, record) => LearningPreference.fromMap(record),
          );

          expect(result.error, isNull);
          expect(
            preferences.get('current-student')?.studentId,
            'current-student',
          );
          expect(preferences.get('old-student'), isNull);
        },
      );

      test(
        'validates all selected boxes before applying an overwrite',
        () async {
          final attempts = await Hive.openBox(HiveBoxNames.attempts);
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await attempts.put('old', 'keep attempt');
          await sessions.put('existing', 'keep session');

          final result = await service.applyRestore(
            {
              HiveBoxNames.attempts: [
                {'id': 'new'},
              ],
              HiveBoxNames.sessions: [
                {'id': 'invalid-type'},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );

          expect(result.isFailure, isTrue);
          expect(attempts.toMap(), {'old': 'keep attempt'});
          expect(sessions.toMap(), {'existing': 'keep session'});
        },
      );

      test('a write failure rolls back boxes already written', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        final attempts = await Hive.openBox(HiveBoxNames.attempts);
        await sessions.put('keep', 'original-session');
        await attempts.put('keep', 'original-attempt');

        final failing = _FailingRestoreService(HiveBoxNames.attempts);
        final result = await failing.applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'keep', '_backupValue': 'new-session'},
              {'_backupKey': 'added', '_backupValue': 'added-session'},
            ],
            HiveBoxNames.attempts: [
              {'_backupKey': 'keep', '_backupValue': 'new-attempt'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record,
        );

        expect(result.isFailure, isTrue);
        expect(sessions.toMap(), {'keep': 'original-session'});
        expect(attempts.toMap(), {'keep': 'original-attempt'});
      });

      test('round trips the plan_context box with its student key', () async {
        final planContext = await Hive.openBox<String>(
          HiveBoxNames.planContext,
        );
        await planContext.put('student-1', 'plan-123');

        final data = service.collectAllBoxData().data!.boxData;
        expect(data[HiveBoxNames.planContext], hasLength(1));

        final exported = await service.exportAllData(boxData: data);
        expect(exported.isSuccess, isTrue);
        await planContext.clear();
        final restored = await service.restoreData(exported.data!);
        expect(restored.isSuccess, isTrue);
        final applied = await service.applyRestore(
          restored.data!,
          merge: false,
          deserialize: (_, record) => record,
        );
        expect(applied.error, isNull);
        expect(planContext.get('student-1'), 'plan-123');
      });

      PersonalLearningPlan planFor(String studentId, String planId) =>
          PersonalLearningPlan(
            studentId: studentId,
            planId: planId,
            generatedAt: DateTime.utc(2026, 1, 1),
            dailyPlans: [],
            summary: PlanSummary(
              totalQuestions: 1,
              totalMinutes: 30,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.1,
              focusAreas: [],
            ),
            recommendations: [],
          );

      void registerPlanAdapters() {
        if (!Hive.isAdapterRegistered(19)) {
          Hive.registerAdapter(PersonalLearningPlanAdapter());
        }
        if (!Hive.isAdapterRegistered(20)) {
          Hive.registerAdapter(DailyPlanAdapter());
        }
        if (!Hive.isAdapterRegistered(21)) {
          Hive.registerAdapter(PlannedTopicAdapter());
        }
        if (!Hive.isAdapterRegistered(22)) {
          Hive.registerAdapter(PlanSummaryAdapter());
        }
        if (!Hive.isAdapterRegistered(23)) {
          Hive.registerAdapter(PlanRecommendationAdapter());
        }
      }

      test(
        'keeps a working local plan pointer over a restored dangling one (#3341)',
        () async {
          registerPlanAdapters();
          final plans = await Hive.openBox<PersonalLearningPlan>(
            HiveBoxNames.learningPlans,
          );
          final planContext = await Hive.openBox<String>(
            HiveBoxNames.planContext,
          );
          await plans.put('local-plan', planFor('student-1', 'local-plan'));
          await planContext.put('student-1', 'local-plan');

          // Selective restore: the pointer comes back, its plan does not.
          final applied = await service.applyRestore({
            HiveBoxNames.planContext: [
              {'_backupKey': 'student-1', '_backupValue': 'foreign-plan'},
            ],
          }, merge: false, deserialize: (_, record) => record);

          expect(applied.error, isNull);
          expect(planContext.get('student-1'), 'local-plan');

          final repository = PlanRepository();
          await repository.init();
          final loaded = await repository.loadPlan('student-1');
          expect(loaded.data, isNotNull);
          expect(loaded.data!.planId, 'local-plan');
        },
      );

      test(
        'drops a restored pointer when neither it nor the previous one resolves (#3341)',
        () async {
          registerPlanAdapters();
          final plans = await Hive.openBox<PersonalLearningPlan>(
            HiveBoxNames.learningPlans,
          );
          final planContext = await Hive.openBox<String>(
            HiveBoxNames.planContext,
          );
          // Legacy row: the plan id is the student id.
          await plans.put('student-1', planFor('student-1', 'student-1'));
          await planContext.put('student-1', 'stale-plan');

          final applied = await service.applyRestore({
            HiveBoxNames.planContext: [
              {'_backupKey': 'student-1', '_backupValue': 'foreign-plan'},
            ],
          }, merge: false, deserialize: (_, record) => record);

          expect(applied.error, isNull);
          expect(planContext.get('student-1'), isNull);

          final repository = PlanRepository();
          await repository.init();
          final loaded = await repository.loadPlan('student-1');
          expect(loaded.data, isNotNull);
          expect(loaded.data!.planId, 'student-1');
        },
      );

      test('cross-device restore remaps student-id-derived keys', () async {
        if (!Hive.isAdapterRegistered(35)) {
          Hive.registerAdapter(StudentAvailabilityModelAdapter());
        }
        final availability = await Hive.openBox<StudentAvailabilityModel>(
          HiveBoxNames.studentAvailability,
        );
        await Hive.openBox(HiveBoxNames.agentMemory);
        final planContext = await Hive.openBox<String>(
          HiveBoxNames.planContext,
        );

        const remap = (previousId: 'old-student', currentId: 'current-student');
        final result = await service.applyRestore(
          {
            HiveBoxNames.studentAvailability: [
              {
                '_backupKey': 'old-student',
                'studentId': 'current-student',
                'preferredStudyDays': [1, 2, 3],
                'preferredStartHour': 8,
                'preferredEndHour': 20,
                'maxSessionsPerDay': 2,
                'defaultSessionDurationMinutes': 45,
                'blackoutDates': <String>[],
              },
            ],
            HiveBoxNames.agentMemory: [
              {
                '_backupKey': 'agent_fact_old-student_theme',
                '_backupValue': 'dark',
              },
              {
                '_backupKey': 'agent_session_old-student_s1',
                '_backupValue': 'summary',
              },
              {
                '_backupKey': 'agent_sessions_old-student',
                '_backupValue': '["s1"]',
              },
              {
                '_backupKey': 'agent_profile_old-student',
                '_backupValue': '{"grade":"A"}',
              },
            ],
            HiveBoxNames.planContext: [
              {'_backupKey': 'old-student', '_backupValue': 'plan-123'},
            ],
          },
          merge: false,
          deserialize: (boxName, record) =>
              boxName == HiveBoxNames.studentAvailability
              ? StudentAvailabilityModel.fromJson(record)
              : record,
          studentIdRemap: remap,
        );

        expect(result.error, isNull);

        final repository = StudentAvailabilityRepository();
        repository.attachBox(availability);
        final restoredAvailability = await repository.getByStudent(
          'current-student',
        );
        expect(restoredAvailability.isSuccess, isTrue);
        expect(restoredAvailability.data, isNotNull);
        expect(restoredAvailability.data!.preferredStartHour, 8);
        expect((await repository.getByStudent('old-student')).data, isNull);

        final store = AgentMemoryStore();
        await store.init();
        expect(store.recallFact('current-student', 'theme'), 'dark');
        expect(store.getSessionSummary('current-student', 's1'), 'summary');
        expect(store.getSessionIds('current-student'), ['s1']);
        expect(store.getStudentProfile('current-student'), {'grade': 'A'});

        expect(planContext.get('current-student'), 'plan-123');
        expect(planContext.get('old-student'), isNull);
      });

      test(
        'plan_context records for other students keep distinct keys on remap',
        () async {
          final planContext = await Hive.openBox<String>(
            HiveBoxNames.planContext,
          );

          const remap = (
            previousId: 'old-student',
            currentId: 'current-student',
          );
          final result = await service.applyRestore(
            {
              HiveBoxNames.planContext: [
                {'_backupKey': 'old-student', '_backupValue': 'plan-current'},
                {'_backupKey': 'other-student', '_backupValue': 'plan-other'},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
            studentIdRemap: remap,
          );

          expect(result.error, isNull);
          expect(planContext.get('current-student'), 'plan-current');
          expect(planContext.get('other-student'), 'plan-other');
          expect(planContext.get('old-student'), isNull);
          expect(planContext.length, 2);
        },
      );

      test(
        'remaps availability and mastery keys when record studentId is stale (#1609)',
        () async {
          if (!Hive.isAdapterRegistered(35)) {
            Hive.registerAdapter(StudentAvailabilityModelAdapter());
          }
          if (!Hive.isAdapterRegistered(16)) {
            Hive.registerAdapter(MasteryStateAdapter());
          }
          final availability = await Hive.openBox<StudentAvailabilityModel>(
            HiveBoxNames.studentAvailability,
          );
          final mastery = await Hive.openBox<MasteryState>(
            HiveBoxNames.masteryStates,
          );

          final result = await service.applyRestore(
            {
              HiveBoxNames.studentAvailability: [
                {
                  '_backupKey': 'old-student',
                  'studentId': 'old-student',
                  'preferredStudyDays': [1, 2],
                  'preferredStartHour': 8,
                  'preferredEndHour': 20,
                  'maxSessionsPerDay': 2,
                  'defaultSessionDurationMinutes': 45,
                  'blackoutDates': <String>[],
                },
              ],
              HiveBoxNames.masteryStates: [
                {
                  '_backupKey': 'old-student_topic-1',
                  'studentId': 'old-student',
                  'topicId': 'topic-1',
                },
              ],
            },
            merge: false,
            studentIdRemap: (
              previousId: 'old-student',
              currentId: 'current-student',
            ),
            deserialize: (boxName, record) => switch (boxName) {
              HiveBoxNames.studentAvailability =>
                StudentAvailabilityModel.fromJson(record),
              HiveBoxNames.masteryStates => MasteryState(
                studentId: record['studentId'] as String,
                topicId: record['topicId'] as String,
                lastAttempt: DateTime.utc(2026),
                lastUpdated: DateTime.utc(2026),
              ),
              _ => record,
            },
          );

          expect(result.error, isNull);
          expect(availability.get('current-student'), isNotNull);
          expect(availability.get('old-student'), isNull);
          expect(
            mastery.get(buildStorageKey(['current-student', 'topic-1'])),
            isNotNull,
          );
          expect(
            mastery.get(buildStorageKey(['old-student', 'topic-1'])),
            isNull,
          );
        },
      );

      test(
        'a two-student backup restores both students under distinct keys (#4024)',
        () async {
          if (!Hive.isAdapterRegistered(16)) {
            Hive.registerAdapter(MasteryStateAdapter());
          }
          final mastery = await Hive.openBox<MasteryState>(
            HiveBoxNames.masteryStates,
          );

          // The screen reconciled only the backup owner's studentId before
          // restoring; the other student's record kept its own id and key.
          final result = await service.applyRestore(
            {
              HiveBoxNames.masteryStates: [
                {
                  '_backupKey': 'student-a_topic-1',
                  'studentId': 'current-student',
                  'topicId': 'topic-1',
                },
                {
                  '_backupKey': 'student-b_topic-1',
                  'studentId': 'student-b',
                  'topicId': 'topic-1',
                },
              ],
            },
            merge: false,
            studentIdRemap: (
              previousId: 'student-a',
              currentId: 'current-student',
            ),
            deserialize: (boxName, record) => MasteryState(
              studentId: record['studentId'] as String,
              topicId: record['topicId'] as String,
              lastAttempt: DateTime.utc(2026),
              lastUpdated: DateTime.utc(2026),
            ),
          );

          expect(result.error, isNull);
          expect(result.data!.appliedRecords, 2);
          expect(
            mastery.get(buildStorageKey(['current-student', 'topic-1'])),
            isNotNull,
          );
          expect(
            mastery.get(buildStorageKey(['student-b', 'topic-1'])),
            isNotNull,
          );
          expect(
            mastery.get(buildStorageKey(['student-a', 'topic-1'])),
            isNull,
          );
        },
      );

      test(
        'names the box and key when one record cannot be deserialized (#1845)',
        () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await sessions.put('existing', 'keep');

          final result = await service.applyRestore(
            {
              HiveBoxNames.sessions: [
                {'_backupKey': 'good', '_backupValue': 'ok'},
                {'_backupKey': 'bad', 'id': 'broken'},
              ],
            },
            merge: false,
            deserialize: (_, record) {
              if (record['id'] == 'broken') {
                throw const FormatException('bad session');
              }
              return record;
            },
          );

          expect(result.isFailure, isTrue);
          expect(result.failure?.params['box'], HiveBoxNames.sessions);
          expect(result.failure?.technicalDetail, contains('bad'));
          expect(sessions.toMap(), {'existing': 'keep'});
        },
      );

      test(
        'merge restore skips a malformed record and keeps the rest (#1845)',
        () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);

          final result = await service.applyRestore(
            {
              HiveBoxNames.sessions: [
                {'_backupKey': 'good', '_backupValue': 'ok'},
                {'_backupKey': 'bad', 'id': 'broken'},
              ],
            },
            merge: true,
            deserialize: (_, record) {
              if (record['id'] == 'broken') {
                throw const FormatException('bad session');
              }
              return record;
            },
          );

          expect(result.isSuccess, isTrue);
          expect(result.data!.appliedRecords, 1);
          expect(result.data!.skippedRecords, 1);
          expect(sessions.get('good'), 'ok');
          expect(sessions.containsKey('bad'), isFalse);
        },
      );

      test('merge restore skips a corrupt evaluation record and keeps the rest '
          '(#2769)', () async {
        HiveInitializer.registerAdapters();
        final evaluations = await Hive.openBox<QuestionEvaluation>(
          HiveBoxNames.questionEvaluations,
        );
        final good = QuestionEvaluation(
          questionId: 'q-good',
          correctAnswer: 'Paris',
          evaluationType: EvaluationType.fuzzyMatch,
        );

        final result = await service.applyRestore(
          {
            HiveBoxNames.questionEvaluations: [
              {'_backupKey': 'q-good', ...good.toJson()},
              {
                '_backupKey': 'q-bad',
                'questionId': 'q-bad',
                'correctAnswer': 'a',
                // Corrupt enum index: must fail decoding, never become
                // exactMatch.
                'evaluationType': 999,
              },
            ],
          },
          merge: true,
          deserialize: (_, record) => QuestionEvaluation.fromJson(record),
        );

        expect(result.error, isNull);
        expect(result.data!.appliedRecords, 1);
        expect(result.data!.skippedRecords, 1);
        expect(
          evaluations.get('q-good')!.evaluationType,
          EvaluationType.fuzzyMatch,
        );
        expect(evaluations.containsKey('q-bad'), isFalse);
      });

      test('merge restore reports applied and skipped records', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put('existing', 'old');

        final result = await service.applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'existing', '_backupValue': 'new'},
              {'_backupKey': 'fresh', '_backupValue': 'fresh-value'},
              // Legacy record without a key: skipped in merge mode.
              {'_backupValue': 'keyless'},
            ],
          },
          merge: true,
          deserialize: (_, record) => record,
        );

        expect(result.error, isNull);
        expect(result.data!.appliedBoxes, 1);
        expect(result.data!.appliedRecords, 1);
        expect(result.data!.skippedRecords, 2);
        expect(sessions.get('existing'), 'old');
        expect(sessions.get('fresh'), 'fresh-value');
      });

      test('an all-skipped merge reports that nothing was applied', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put('existing', 'old');

        final result = await service.applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'existing', '_backupValue': 'new'},
            ],
          },
          merge: true,
          deserialize: (_, record) => record,
        );

        expect(result.error, isNull);
        expect(result.data!.allSkipped, isTrue);
        expect(result.data!.appliedRecords, 0);
        expect(result.data!.skippedRecords, 1);
        expect(sessions.get('existing'), 'old');
      });

      test(
        'overwrite restore reports every written record as applied',
        () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await sessions.put('stale', 'old');

          final result = await service.applyRestore(
            {
              HiveBoxNames.sessions: [
                {'_backupKey': 'a', '_backupValue': 'va'},
                {'_backupKey': 'b', '_backupValue': 'vb'},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );

          expect(result.error, isNull);
          expect(result.data!.appliedBoxes, 1);
          expect(result.data!.appliedRecords, 2);
          expect(result.data!.skippedRecords, 0);
          expect(sessions.toMap(), {'a': 'va', 'b': 'vb'});
        },
      );

      test(
          'overwrite restore keeps settings keys absent from the backup '
          '(#3485)', () async {
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put('onboarding_completed', true);
        await settings.put('autoBackupIntervalDays', 7);
        await settings.put('prepBudgetCaps', {'lesson_prep': 900});

        final result = await service.applyRestore({
          HiveBoxNames.settings: [
            {
              '_backupKey': 'settings',
              ...SettingsBox(themeMode: 1, fontSize: 20.0).toJson(),
            },
          ],
        }, merge: false, deserialize: (boxName, record) {
          if (boxName == HiveBoxNames.settings) {
            return DataBackupService.decodeSettingsRecord(record);
          }
          return record;
        });

        expect(result.error, isNull);
        // Device-local settings keys that an older backup does not contain are
        // not stale data: overwrite restore merges onto the current settings
        // instead of silently resetting them (#3485).
        expect(settings.get('onboarding_completed'), isTrue);
        expect(settings.get('autoBackupIntervalDays'), 7);
        expect(settings.get('prepBudgetCaps'), {'lesson_prep': 900});
        // The settings payload itself is still restored from the backup.
        final restored =
            Map<String, dynamic>.from(settings.get('settings') as Map);
        expect(restored['themeMode'], 1);
        expect(restored['fontSize'], 20.0);
      });

      test(
        'overwrite restore keeps a box whose only record was skipped '
        '(#4053)',
        () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await sessions.put('keep', 'old');

          final result = await service.applyRestore({
            HiveBoxNames.sessions: [
              // Legacy record without a key or identity field: skipped.
              {'_backupValue': 'keyless'},
            ],
          }, merge: false, deserialize: (_, record) => record);

          expect(result.error, isNull);
          expect(result.data!.appliedRecords, 0);
          expect(result.data!.skippedRecords, 1);
          expect(result.data!.skippedBoxes, [HiveBoxNames.sessions]);
          // An empty write used to make overwrite mode delete every key.
          expect(sessions.toMap(), {'keep': 'old'});
        },
      );

      test(
        'overwrite restore does not delete stale keys of a box with skipped '
        'records (#4053)',
        () async {
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await sessions.put('keep', 'old');
          await sessions.put('other', 'also-old');

          final result = await service.applyRestore({
            HiveBoxNames.sessions: [
              {'_backupKey': 'fresh', '_backupValue': 'new'},
              // Could have replaced either existing key: unknown.
              {'_backupValue': 'keyless'},
            ],
          }, merge: false, deserialize: (_, record) => record);

          expect(result.error, isNull);
          expect(result.data!.appliedRecords, 1);
          expect(result.data!.skippedRecords, 1);
          expect(result.data!.skippedBoxes, [HiveBoxNames.sessions]);
          expect(sessions.get('fresh'), 'new');
          expect(sessions.get('keep'), 'old');
          expect(sessions.get('other'), 'also-old');
        },
      );

      test('overwrite restore still clears a genuinely empty backup box',
          () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put('stale', 'old');

        final result = await service.applyRestore({
          HiveBoxNames.sessions: <Map<String, dynamic>>[],
        }, merge: false, deserialize: (_, record) => record);

        expect(result.error, isNull);
        expect(result.data!.skippedRecords, 0);
        expect(result.data!.skippedBoxes, isEmpty);
        expect(sessions.isEmpty, isTrue);
      });

      test('restore re-runs the session migration for legacy rows', () async {
        HiveInitializer.registerAdapters();
        final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
        await versions.put('version', DatabaseMigration.currentVersionNum);
        await versions.put(SessionMigrationService.flag, 1);
        final legacy = await Hive.openBox<String>(HiveBoxNames.sessions);
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        final typed = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final result = await service.applyRestore({
          HiveBoxNames.sessions: [
            {
              '_backupKey': 'legacy-1',
              '_backupValue': jsonEncode({
                'id': 'legacy-1',
                'startTime': '2025-01-01T10:00:00.000Z',
                'plannedDurationMinutes': 25,
              }),
            },
          ],
        }, merge: false, deserialize: (_, record) => record);

        expect(result.error, isNull);
        expect(typed.get('legacy-1'), isA<Session>());
        expect(typed.get('legacy-1')!.id, 'legacy-1');
        expect(legacy.containsKey('legacy-1'), isFalse);
        expect(versions.get(SessionMigrationService.flag), 1);
      });

      test(
        'rejects a wrong-typed agent_memory record before writing (#1118)',
        () async {
          final agentMemory = await Hive.openBox(HiveBoxNames.agentMemory);
          await agentMemory.put('agent_fact_s1_theme', 'dark');

          final result = await service.applyRestore(
            {
              HiveBoxNames.agentMemory: [
                {
                  '_backupKey': 'agent_fact_s1_theme',
                  '_backupValue': ['not', 'a', 'string'],
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );

          expect(result.isFailure, isTrue);
          expect(result.failure?.code, DataFailureCode.invalidBackupRecord);
          expect(agentMemory.get('agent_fact_s1_theme'), 'dark');
        },
      );

      test(
        'rejects wrong-typed settings values before writing (#1118)',
        () async {
          final settings = await Hive.openBox(HiveBoxNames.settings);
          await settings.putAll({
            'autoBackupIntervalDays': 7,
            'settings': {'themeMode': 1},
          });

          final badInterval = await service.applyRestore(
            {
              HiveBoxNames.settings: [
                {
                  '_backupKey': 'autoBackupIntervalDays',
                  '_backupValue': 'weekly',
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(badInterval.isFailure, isTrue);
          expect(settings.get('autoBackupIntervalDays'), 7);

          final badSettings = await service.applyRestore(
            {
              HiveBoxNames.settings: [
                {'_backupKey': 'settings', '_backupValue': 42},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(badSettings.isFailure, isTrue);
          expect(settings.get('settings'), {'themeMode': 1});
        },
      );

      test(
        'drops a restored lastAutoBackupPath and keeps valid settings (#1116)',
        () async {
          final settings = await Hive.openBox(HiveBoxNames.settings);
          await settings.put('lastAutoBackupPath', '/docs/stale.sk...bak');

          final result = await service.applyRestore(
            {
              HiveBoxNames.settings: [
                {
                  '_backupKey': 'lastAutoBackupPath',
                  '_backupValue': '/etc/passwd',
                },
                {'_backupKey': 'autoBackupIntervalDays', '_backupValue': 7},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
        expect(result.error, isNull);
        // The untrusted path from the backup is never restored; the existing
        // device-local path is kept because overwrite restore merges onto the
        // current settings (#3485).
        expect(settings.get('lastAutoBackupPath'), '/docs/stale.sk...bak');
        expect(settings.get('autoBackupIntervalDays'), 7);
        },
      );

      test(
        're-derives backup paths inside the documents directory (#1116)',
        () {
          expect(
            DataBackupService.resolveTrustedBackupPath('/etc/passwd', '/docs'),
            path.join(path.normalize('/docs'), 'passwd'),
          );
          expect(
            DataBackupService.resolveTrustedBackupPath(
              '../../etc/passwd',
              '/docs',
            ),
            path.join(path.normalize('/docs'), 'passwd'),
          );
          expect(
            DataBackupService.resolveTrustedBackupPath(
              '/docs/../secret/sk.sk...bak',
              '/docs',
            ),
            path.join(path.normalize('/docs'), 'sk.sk...bak'),
          );
          expect(
            DataBackupService.resolveTrustedBackupPath('', '/docs'),
            isNull,
          );
          expect(
            DataBackupService.isPathInsideDirectory(
              '/docs/a.sk...bak',
              '/docs',
            ),
            isTrue,
          );
          expect(
            DataBackupService.isPathInsideDirectory(
              '/docs/../etc/passwd',
              '/docs',
            ),
            isFalse,
          );
          expect(
            DataBackupService.isPathInsideDirectory('/etc/passwd', '/docs'),
            isFalse,
          );
        },
      );

      test('derives the backup student id from storage keys (#1128)', () {
        expect(
          DataBackupService.deriveBackupStudentId({
            HiveBoxNames.planContext: [
              {'_backupKey': 'old-student', '_backupValue': 'plan-1'},
            ],
          }),
          'old-student',
        );
        expect(
          DataBackupService.deriveBackupStudentId({
            HiveBoxNames.agentMemory: [
              {
                '_backupKey': 'agent_fact_old-student_theme',
                '_backupValue': 'dark',
              },
            ],
          }),
          'old-student',
        );
        expect(
          DataBackupService.deriveBackupStudentId({
            HiveBoxNames.agentMemory: [
              {'_backupKey': 'agent_profile_old-student', '_backupValue': '{}'},
            ],
          }),
          'old-student',
        );
        expect(
          DataBackupService.deriveBackupStudentId({
            HiveBoxNames.agentMemory: [
              {
                '_backupKey': 'agent_session_old-student_s1',
                '_backupValue': 'sum',
              },
            ],
          }),
          'old-student',
        );
        expect(
          DataBackupService.deriveBackupStudentId({
            HiveBoxNames.topics: [
              {'studentId': 'field-student', 'id': 't1'},
            ],
          }),
          'field-student',
        );
        expect(
          DataBackupService.deriveBackupStudentId({
            HiveBoxNames.topics: [
              {'id': 't1'},
            ],
          }),
          isNull,
        );
      });

      test('map-valued dynamic boxes reject non-Map records (#1118)', () async {
        final answers = await Hive.openBox(HiveBoxNames.answers);
        await answers.put('a1', {'score': 1});

        final rejected = await service.applyRestore(
          {
            HiveBoxNames.answers: [
              {'_backupKey': 'a1', '_backupValue': 'not-a-map'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record,
        );
        expect(rejected.isFailure, isTrue);
        expect(answers.get('a1'), {'score': 1});

        final accepted = await service.applyRestore(
          {
            HiveBoxNames.answers: [
              {
                '_backupKey': 'a1',
                '_backupValue': {'score': 2},
              },
            ],
          },
          merge: false,
          deserialize: (_, record) => record,
        );
        expect(accepted.error, isNull);
        expect(answers.get('a1'), {'score': 2});
      });

      test(
        'model dynamic boxes reject plain maps before writing (#1118)',
        () async {
          await Hive.openBox(HiveBoxNames.lessonBlocks);
          final badBlock = await service.applyRestore(
            {
              HiveBoxNames.lessonBlocks: [
                {
                  '_backupKey': 'b1',
                  '_backupValue': {'id': 'b1'},
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(badBlock.isFailure, isTrue);
          expect(badBlock.failure?.code, DataFailureCode.invalidBackupRecord);

          await Hive.openBox(HiveBoxNames.tasks);
          final badTask = await service.applyRestore(
            {
              HiveBoxNames.tasks: [
                {
                  '_backupKey': 't1',
                  '_backupValue': {'id': 't1'},
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(badTask.isFailure, isTrue);
          expect(badTask.failure?.code, DataFailureCode.invalidBackupRecord);
        },
      );

      test(
        'dashboard layout prefs accept scalars/DateTime, reject lists (#1118)',
        () async {
          final prefs = await Hive.openBox(HiveBoxNames.dashboardLayoutPrefs);

          final scalars = await service.applyRestore(
            {
              HiveBoxNames.dashboardLayoutPrefs: [
                {'_backupKey': 'layout', '_backupValue': 'grid'},
                {
                  '_backupKey': 'updated',
                  '_backupValue': '2026-01-15T10:00:00.000',
                  '_backupValueType': 'DateTime',
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(scalars.error, isNull);
          expect(prefs.get('layout'), 'grid');
          expect(prefs.get('updated'), isA<DateTime>());

          final rejected = await service.applyRestore(
            {
              HiveBoxNames.dashboardLayoutPrefs: [
                {
                  '_backupKey': 'bad',
                  '_backupValue': [1, 2],
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(rejected.isFailure, isTrue);
          expect(prefs.get('bad'), isNull);
        },
      );

      test(
        'profile box requires String agent keys and UserProfile otherwise (#1118)',
        () async {
          final profile = await Hive.openBox(HiveBoxNames.profile);

          final accepted = await service.applyRestore(
            {
              HiveBoxNames.profile: [
                {
                  '_backupKey': 'current_profile',
                  '_backupValue': '{"id":"u1"}',
                },
                {
                  '_backupKey': 'agent_prefs',
                  '_backupValue': '{"theme":"dark"}',
                },
                {'_backupKey': 'language', '_backupValue': 'es'},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(accepted.error, isNull);
          expect(profile.get('current_profile'), '{"id":"u1"}');
          expect(profile.get('language'), 'es');

          final badLanguage = await service.applyRestore(
            {
              HiveBoxNames.profile: [
                {'_backupKey': 'language', '_backupValue': 42},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(badLanguage.isFailure, isTrue);

          final badCurrent = await service.applyRestore(
            {
              HiveBoxNames.profile: [
                {
                  '_backupKey': 'current_profile',
                  '_backupValue': {'id': 'u2'},
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(badCurrent.isFailure, isTrue);

          final badUser = await service.applyRestore(
            {
              HiveBoxNames.profile: [
                {
                  '_backupKey': 'user-1',
                  '_backupValue': {'id': 'u1'},
                },
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );
          expect(badUser.isFailure, isTrue);
          expect(profile.get('user-1'), isNull);
        },
      );

      test(
        'settings validator covers num/bool/string/unknown/non-string keys (#1118)',
        () async {
          final settings = await Hive.openBox(HiveBoxNames.settings);

          Future<void> restoreOne(
            Object? key,
            Object? value, {
            required bool succeeds,
          }) async {
            final result = await service.applyRestore(
              {
                HiveBoxNames.settings: [
                  {'_backupKey': key, '_backupValue': value},
                ],
              },
              merge: false,
              deserialize: (_, record) => record,
            );
            expect(
              result.isSuccess,
              succeeds,
              reason: 'key=$key value=$value error=${result.error}',
            );
          }

          await restoreOne('fontSize', 16.5, succeeds: true);
          expect(settings.get('fontSize'), 16.5);
          await restoreOne('fontSize', 'big', succeeds: false);
          expect(settings.get('fontSize'), 16.5);

          await restoreOne('reduceMotion', true, succeeds: true);
          expect(settings.get('reduceMotion'), isTrue);
          await restoreOne('reduceMotion', 'yes', succeeds: false);

          await restoreOne('llmProvider', 'openRouter', succeeds: true);
          await restoreOne('settings', {'themeMode': 2}, succeeds: true);
          expect(settings.get('settings'), {'themeMode': 2});

          await restoreOne('customThing', {'a': 1}, succeeds: true);
          expect(settings.get('customThing'), {'a': 1});
          await restoreOne('customList', [1, 2], succeeds: false);
          expect(settings.get('customList'), isNull);

          await restoreOne(SettingsService.wellbeingRemindersKey, [
            {'reminderType': 'bedtime', 'enabled': true, 'time': '22:00'},
          ], succeeds: true);
          expect(settings.get(SettingsService.wellbeingRemindersKey), [
            {'reminderType': 'bedtime', 'enabled': true, 'time': '22:00'},
          ]);
          await restoreOne(SettingsService.wellbeingRemindersKey, [
            'not-a-map',
          ], succeeds: false);
          expect(
            settings.get(SettingsService.wellbeingRemindersKey),
            isA<List>(),
          );

          await restoreOne(42, 'x', succeeds: false);
        },
      );

      test(
        'derives student id from availability/preference keys, skips malformed keys (#1128)',
        () {
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.studentAvailability: [
                {'_backupKey': 'avail-student', '_backupValue': 'x'},
              ],
            }),
            'avail-student',
          );
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.learningPreferences: [
                {'_backupKey': 'pref-student', '_backupValue': 'x'},
              ],
            }),
            'pref-student',
          );
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.agentMemory: [
                {
                  '_backupKey': 'agent_sessions_sess-student',
                  '_backupValue': 'x',
                },
              ],
            }),
            'sess-student',
          );
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.agentMemory: [
                {'_backupKey': 'agent_fact_noseparator', '_backupValue': 'x'},
              ],
            }),
            isNull,
          );
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.agentMemory: [
                {'_backupKey': 'unrelated_key', '_backupValue': 'x'},
              ],
            }),
            isNull,
          );
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.planContext: [
                {'_backupKey': '', '_backupValue': 'x'},
              ],
            }),
            isNull,
          );
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.planContext: [
                {'_backupKey': 42, '_backupValue': 'x'},
              ],
            }),
            isNull,
          );
          expect(
            DataBackupService.deriveBackupStudentId({
              HiveBoxNames.topics: [
                {'studentId': '', 'id': 't1'},
              ],
            }),
            isNull,
          );
        },
      );

      test(
        'trusted backup path rejects name-less values and strips windows dirs (#1116)',
        () {
          expect(
            DataBackupService.resolveTrustedBackupPath('..', '/docs'),
            isNull,
          );
          expect(
            DataBackupService.resolveTrustedBackupPath('/docs/.', '/docs'),
            isNull,
          );
          expect(
            DataBackupService.resolveTrustedBackupPath('   ', '/docs'),
            isNull,
          );
          expect(
            DataBackupService.resolveTrustedBackupPath(
              r'C:\Users\evil\backup.sk...',
              '/docs',
            ),
            path.join(path.normalize('/docs'), 'backup.sk...'),
          );
        },
      );

      test(
        'selective restore of only plan_context and agent_memory remaps the student id (#1128)',
        () async {
          await Hive.openBox(HiveBoxNames.agentMemory);
          final planContext = await Hive.openBox<String>(
            HiveBoxNames.planContext,
          );

          final data = {
            HiveBoxNames.planContext: [
              {'_backupKey': 'old-student', '_backupValue': 'plan-123'},
            ],
            HiveBoxNames.agentMemory: [
              {
                '_backupKey': 'agent_fact_old-student_theme',
                '_backupValue': 'dark',
              },
            ],
          };
          final backupStudentId = DataBackupService.deriveBackupStudentId(data);
          expect(backupStudentId, 'old-student');

          final result = await service.applyRestore(
            data,
            merge: false,
            deserialize: (_, record) => record,
            studentIdRemap: (
              previousId: backupStudentId!,
              currentId: 'current-student',
            ),
          );

          expect(result.error, isNull);
          expect(planContext.get('current-student'), 'plan-123');
          expect(planContext.get('old-student'), isNull);

          final store = AgentMemoryStore();
          await store.init();
          expect(store.recallFact('current-student', 'theme'), 'dark');
          expect(store.recallFact('old-student', 'theme'), isNull);
        },
      );

      test(
        'an undeclared dynamic box rejects every record (fail closed)',
        () async {
          final box = await Hive.openBox('uncontracted_test_box');
          addTearDown(box.deleteFromDisk);
          final target = service.openRestoreTarget('uncontracted_test_box');

          expect(
            DataBackupService.dynamicBoxContract('uncontracted_test_box'),
            isNull,
          );
          expect(target.accepts('key', 'anything'), isFalse);
          expect(target.accepts('key', {'a': 1}), isFalse);
        },
      );

      test('every declared record contract belongs to a real backup box', () {
        final backupBoxes = HiveBoxNames.allBackupBoxes.toSet();
        for (final name in DataBackupService.declaredDynamicBoxNames) {
          expect(backupBoxes, contains(name));
          expect(DataBackupService.dynamicBoxContract(name), isNotNull);
        }
      });

      group('settings restore contract', () {
        test('accepts every key the real settings writers store', () async {
          final settings = await Hive.openBox(HiveBoxNames.settings);
          final target = service.openRestoreTarget(HiveBoxNames.settings);

          final prepBudget = PrepBudgetRepository();
          expect((await prepBudget.init()).isSuccess, isTrue);
          final saved = await prepBudget.save(
            const PrepBudget(
              enabled: false,
              caps: {PrepCategory.lessonPrep: 123},
              quietHoursStart: 22,
              quietHoursEnd: 7,
              disabledSubjects: {'math'},
              window: PrepBudgetWindow.day,
            ),
          );
          expect(saved.isSuccess, isTrue);
          expect(await SettingsService.setMentorCheckinFrequency(5), isTrue);
          expect(
            await SettingsService.setMentorLastCheckin(
              DateTime.utc(2026, 1, 2),
            ),
            isTrue,
          );
          expect(
            await SettingsService.saveWellbeingReminder({
              'reminderType': 'bedtime',
              'time': '22:00',
              'enabled': true,
            }),
            isTrue,
          );
          expect(
            await SettingsService.setSyllabusFocus({
              'subjectId': 'math',
              'subjectTitle': 'Mathematics',
              'days': 14,
              'expiresAt': '2026-01-05T00:00:00.000Z',
            }),
            isTrue,
          );

          expect(settings.keys, isNotEmpty);
          for (final key in settings.keys) {
            final value = settings.get(key);
            expect(
              target.accepts(key, value),
              isTrue,
              reason:
                  'settings key "$key" (${value.runtimeType}) is '
                  'written in lib/ but rejected by the restore contract',
            );
          }
        });

        test(
          'restores a backup carrying prep-budget disabled subjects',
          () async {
            final settings = await Hive.openBox(HiveBoxNames.settings);

            final result = await service.applyRestore(
              {
                HiveBoxNames.settings: [
                  {
                    '_backupKey': 'prepBudgetDisabledSubjects',
                    '_backupValue': ['math'],
                  },
                ],
              },
              merge: false,
              deserialize: (_, record) => record,
            );

            expect(result.error, isNull);
            expect(settings.get('prepBudgetDisabledSubjects'), ['math']);
          },
        );

        test('pins the declared shape of specialised settings keys', () async {
          await Hive.openBox(HiveBoxNames.settings);
          final target = service.openRestoreTarget(HiveBoxNames.settings);

          expect(target.accepts('dailyCapMinutes', 30), isTrue);
          expect(target.accepts('dailyCapMinutes', '30'), isFalse);
          expect(target.accepts('mentorCheckinFrequencyDays', 3), isTrue);
          expect(target.accepts('mentorCheckinFrequencyDays', null), isFalse);
          expect(target.accepts('apiKeyBannerDismissedTime', 1000), isTrue);
          expect(target.accepts('apiKeyBannerDismissedTime', '1000'), isFalse);
          expect(
            target.accepts('wellbeing_reminders', [
              {'time': '18:00'},
            ]),
            isTrue,
          );
          expect(target.accepts('wellbeing_reminders', ['18:00']), isFalse);
          expect(
            target.accepts('prepBudgetDisabledSubjects', ['math', 'physics']),
            isTrue,
          );
          expect(target.accepts('prepBudgetDisabledSubjects', [1]), isFalse);
          expect(target.accepts('prepBudgetDisabledSubjects', 'math'), isFalse);
          expect(target.accepts('settings', {'themeMode': 2}), isTrue);
          expect(target.accepts('settings', 'themeMode'), isFalse);
          expect(
            target.accepts('syllabus_focus', {
              'subjectId': 'math',
              'days': 14,
              'expiresAt': '2026-01-05T00:00:00.000Z',
            }),
            isTrue,
          );
          expect(
            target.accepts('syllabus_focus', 'math'),
            isFalse,
            reason: 'the persisted focus is a Map record, not a scalar',
          );
        });

        test('undeclared settings keys accept scalars and maps only', () async {
          await Hive.openBox(HiveBoxNames.settings);
          final target = service.openRestoreTarget(HiveBoxNames.settings);

          expect(target.accepts('aFutureFeatureKey', 'text'), isTrue);
          expect(target.accepts('aFutureFeatureKey', 3), isTrue);
          expect(target.accepts('aFutureFeatureKey', {'a': 1}), isTrue);
          expect(
            target.accepts('aFutureFeatureKey', DateTime.utc(2026)),
            isTrue,
          );
          expect(target.accepts('aFutureFeatureKey', Object()), isFalse);
          expect(
            target.accepts('aFutureFeatureKey', ['a', 1]),
            isFalse,
            reason: 'a List must be declared with its shape in the table',
          );
        });
      });

      group('legacy backups without _backupKey (#3901)', () {
        test(
          'overwrite derives keys from identity fields instead of aborting',
          () async {
            HiveInitializer.registerAdapters();
            final plans = await Hive.openBox<PersonalLearningPlan>(
              HiveBoxNames.learningPlans,
            );
            final evaluations = await Hive.openBox<QuestionEvaluation>(
              HiveBoxNames.questionEvaluations,
            );
            final dependencies = await Hive.openBox<TopicDependency>(
              HiveBoxNames.topicDependencies,
            );

            final plan = PersonalLearningPlan(
              studentId: 'stu1',
              planId: 'plan-1',
              generatedAt: DateTime.utc(2025, 1, 1),
              dailyPlans: const [],
              summary: PlanSummary(
                totalQuestions: 0,
                totalMinutes: 0,
                newTopics: 0,
                reviewTopics: 0,
                estimatedCoverage: 0,
                focusAreas: const [],
              ),
              recommendations: const [],
            );
            final evaluation = QuestionEvaluation(
              questionId: 'q-1',
              correctAnswer: 'Paris',
            );
            final dependency = TopicDependency(topicId: 't-1');
            // A pre-57b72573 export carries no _backupKey and no 'id' entry.
            expect(plan.toJson().containsKey('_backupKey'), isFalse);
            expect(plan.toJson().containsKey('id'), isFalse);

            final result = await service.applyRestore(
              {
                HiveBoxNames.learningPlans: [plan.toJson()],
                HiveBoxNames.questionEvaluations: [evaluation.toJson()],
                HiveBoxNames.topicDependencies: [dependency.toJson()],
              },
              merge: false,
              deserialize: (boxName, record) => switch (boxName) {
                HiveBoxNames.learningPlans => PersonalLearningPlan.fromJson(
                  record,
                ),
                HiveBoxNames.questionEvaluations => QuestionEvaluation.fromJson(
                  record,
                ),
                HiveBoxNames.topicDependencies => TopicDependency.fromJson(
                  record,
                ),
                _ => record,
              },
            );

            expect(result.error, isNull);
            expect(result.data!.appliedRecords, 3);
            expect(result.data!.skippedRecords, 0);
            expect(plans.get('plan-1')?.planId, 'plan-1');
            expect(evaluations.get('q-1')?.correctAnswer, 'Paris');
            expect(dependencies.get('t-1')?.topicId, 't-1');
          },
        );

        test('old settings records keep distinct keys (#563)', () async {
          final settings = await Hive.openBox<dynamic>(HiveBoxNames.settings);
          final budgetKey = PrepCategory.values.first.taskTypeKey;

          final result = await service.applyRestore(
            {
              HiveBoxNames.settings: [
                {'themeMode': 1},
                {budgetKey: 100},
                {'id': 'profile-1', 'name': 'Ann'},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
          );

          expect(result.error, isNull);
          expect(result.data!.appliedRecords, 3);
          expect(
            settings.keys,
            containsAll(['settings', 'prepBudgetCaps', 'profile-1']),
          );
        });

        test('merge restores legacy records once, then skips them', () async {
          HiveInitializer.registerAdapters();
          final evaluations = await Hive.openBox<QuestionEvaluation>(
            HiveBoxNames.questionEvaluations,
          );
          final legacy = [
            QuestionEvaluation(
              questionId: 'q-1',
              correctAnswer: 'Paris',
            ).toJson(),
          ];

          final first = await service.applyRestore(
            {HiveBoxNames.questionEvaluations: legacy},
            merge: true,
            deserialize: (_, record) => QuestionEvaluation.fromJson(record),
          );
          expect(first.error, isNull);
          expect(first.data!.appliedRecords, 1);
          expect(first.data!.skippedRecords, 0);

          final second = await service.applyRestore(
            {HiveBoxNames.questionEvaluations: legacy},
            merge: true,
            deserialize: (_, record) => QuestionEvaluation.fromJson(record),
          );
          expect(second.error, isNull);
          expect(second.data!.appliedRecords, 0);
          expect(second.data!.skippedRecords, 1);
          expect(evaluations.get('q-1')?.correctAnswer, 'Paris');
        });

        test(
          'overwrite skips an unkeyable record and reports the count',
          () async {
            final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
            await sessions.put('keep', 'old');

            final result = await service.applyRestore(
              {
                HiveBoxNames.sessions: [
                  {'_backupValue': 'keyless'},
                  {'_backupKey': 'a', '_backupValue': 'va'},
                ],
              },
              merge: false,
              deserialize: (_, record) => record,
            );

          expect(result.error, isNull);
          expect(result.data!.appliedRecords, 1);
          expect(result.data!.skippedRecords, 1);
          expect(result.data!.skippedBoxes, [HiveBoxNames.sessions]);
          // Overwrite writes the keyed record and keeps the current keys: the
          // keyless record is dropped but reported, and the entry it could
          // not replace must not be deleted (#3901, #4053).
          expect(sessions.toMap(), {'keep': 'old', 'a': 'va'});
        });

        test(
          'legacy mastery metric rows restore under a composite key',
          () async {
            HiveInitializer.registerAdapters();
            final metrics = await Hive.openBox<MasteryImprovementMetric>(
              HiveBoxNames.masteryImprovementMetrics,
            );
            final metric = MasteryImprovementMetric(
              date: DateTime.utc(2025, 1, 15, 12),
              studentId: 'stu1',
              topicId: 'topic1',
              previousAccuracy: 0.5,
              currentAccuracy: 0.8,
              accuracyDelta: 0.3,
              previousMasteryLevel: 0.4,
              currentMasteryLevel: 0.7,
              previousLevel: MasteryLevel.browsing,
              currentLevel: MasteryLevel.proficient,
            );

            final result = await service.applyRestore(
              {
                HiveBoxNames.masteryImprovementMetrics: [metric.toJson()],
              },
              merge: false,
              deserialize: (_, record) =>
                  MasteryImprovementMetric.fromJson(record),
            );

            expect(result.error, isNull);
            expect(result.data!.appliedRecords, 1);
            expect(metrics.values.single.studentId, 'stu1');
          },
        );
      });

      test('rejects an empty student id remap instead of rewriting keys (#330)',
          () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);

        final result = await service.applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'keep', '_backupValue': 'value'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record,
          studentIdRemap: (previousId: 'old-student', currentId: ''),
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('student id remap'));
        expect(sessions.get('keep'), isNull,
            reason: 'an invalid remap must abort before any write');
      });
    });

    group('concurrent writes and duplicate keys (#1483, #1485)', () {
      test('keeps a record written concurrently during a successful overwrite '
          'restore (#1483)', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put('existing', 'old');

        final concurrent = _ConcurrentAndFailingRestoreService(
          concurrentBox: HiveBoxNames.sessions,
        );
        final result = await concurrent.applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'existing', '_backupValue': 'restored'},
              {'_backupKey': 'fresh', '_backupValue': 'fresh-value'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record,
        );

        expect(result.error, isNull);
        expect(sessions.get('existing'), 'restored');
        expect(sessions.get('fresh'), 'fresh-value');
        expect(
          sessions.get(_ConcurrentWriterRestoreTarget.concurrentKey),
          _ConcurrentWriterRestoreTarget.concurrentValue,
          reason: 'a concurrent write must not be treated as stale',
        );
      });

      test('keeps a record written concurrently when a restore fails and '
          'rolls back (#1483)', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        final planContext = await Hive.openBox<String>(
          HiveBoxNames.planContext,
        );
        await sessions.put('existing', 'original-session');
        await planContext.put('student-1', 'original-plan');

        final failing = _ConcurrentAndFailingRestoreService(
          concurrentBox: HiveBoxNames.sessions,
          failBox: HiveBoxNames.planContext,
        );
        final result = await failing.applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'existing', '_backupValue': 'new-session'},
              {'_backupKey': 'added', '_backupValue': 'added-session'},
            ],
            HiveBoxNames.planContext: [
              {'_backupKey': 'student-1', '_backupValue': 'new-plan'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record,
        );

        expect(result.isFailure, isTrue);
        expect(sessions.get('existing'), 'original-session');
        expect(sessions.containsKey('added'), isFalse);
        expect(
          sessions.get(_ConcurrentWriterRestoreTarget.concurrentKey),
          _ConcurrentWriterRestoreTarget.concurrentValue,
          reason: 'rollback must not delete a concurrent write',
        );
        expect(planContext.get('student-1'), 'original-plan');
      });

      test('merge restore skips a duplicate derived key (#1485)', () async {
        final planContext = await Hive.openBox<String>(
          HiveBoxNames.planContext,
        );

        final result = await service.applyRestore(
          {
            HiveBoxNames.planContext: [
              {'_backupKey': 'old-student', '_backupValue': 'plan-first'},
              {'_backupKey': 'old-student', '_backupValue': 'plan-second'},
            ],
          },
          merge: true,
          deserialize: (_, record) => record,
          studentIdRemap: (
            previousId: 'old-student',
            currentId: 'current-student',
          ),
        );

        expect(result.error, isNull);
        expect(result.data!.appliedRecords, 1);
        expect(result.data!.skippedRecords, 1);
        expect(planContext.get('current-student'), 'plan-first');
        expect(planContext.length, 1);
      });

      test(
        'overwrite restore still reports a duplicate derived key (#1485)',
        () async {
          final planContext = await Hive.openBox<String>(
            HiveBoxNames.planContext,
          );

          final result = await service.applyRestore(
            {
              HiveBoxNames.planContext: [
                {'_backupKey': 'old-student', '_backupValue': 'plan-first'},
                {'_backupKey': 'old-student', '_backupValue': 'plan-second'},
              ],
            },
            merge: false,
            deserialize: (_, record) => record,
            studentIdRemap: (
              previousId: 'old-student',
              currentId: 'current-student',
            ),
          );

          expect(result.isFailure, isTrue);
          expect(result.failure?.technicalDetail, contains('Duplicate backup key'));
          expect(planContext.isEmpty, isTrue);
        },
      );
    });

    group('clearStudyData', () {
      test('removes the active plan selection along with study data', () async {
        final planContext = await Hive.openBox<String>(
          HiveBoxNames.planContext,
        );
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await planContext.put('student-1', 'plan-123');
        await sessions.put('s1', '{"id":"s1"}');

        final result = await service.clearStudyData();

        expect(result.error, isNull);
        expect(planContext.isEmpty, isTrue);
        expect(sessions.isEmpty, isTrue);
      });

      test(
        'a failing clear restores already-cleared boxes and names the box',
        () async {
          final planContext = await Hive.openBox<String>(
            HiveBoxNames.planContext,
          );
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await planContext.put('student-1', 'plan-123');
          await sessions.put('s1', '{"id":"s1"}');

          final failing = _FailingClearService(HiveBoxNames.sessions);
          final result = await failing.clearStudyData();

          expect(result.isFailure, isTrue);
          // The failure names the box instead of a generic message.
          expect(result.error, contains(HiveBoxNames.sessions));
          // planContext was cleared before the failure and is restored.
          expect(planContext.toMap(), {'student-1': 'plan-123'});
          // The failing box never lost its data either.
          expect(sessions.toMap(), {'s1': '{"id":"s1"}'});
        },
      );

      test('a throwing snapshot returns a failure instead of escaping',
          () async {
        final planContext = await Hive.openBox<String>(
          HiveBoxNames.planContext,
        );
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await planContext.put('student-1', 'plan-123');
        await sessions.put('s1', '{"id":"s1"}');

        final failing = _FailingClearService(
          HiveBoxNames.sessions,
          throwOnRead: true,
        );
        final result = await failing.clearStudyData();

        expect(result.isFailure, isTrue);
        expect(result.error, contains(HiveBoxNames.sessions));
        // Nothing was cleared: the snapshot failed before any step ran.
        expect(planContext.toMap(), {'student-1': 'plan-123'});
        expect(sessions.toMap(), {'s1': '{"id":"s1"}'});
      });

      test('names a box whose rollback also fails as unrecovered', () async {
        final planContext = await Hive.openBox<String>(
          HiveBoxNames.planContext,
        );
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await planContext.put('student-1', 'plan-123');
        await sessions.put('s1', '{"id":"s1"}');

        final failing = _FailingClearService(
          HiveBoxNames.sessions,
          unrecoverable: true,
        );
        final result = await failing.clearStudyData();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('could not recover boxes'));
        expect(result.error, contains(HiveBoxNames.sessions));
        // Boxes cleared before the failure are still restored.
        expect(planContext.toMap(), {'student-1': 'plan-123'});
      });

      test('a failure while snapshotting returns the generic clear '
          'failure (no box had started clearing)', () async {
        final attempts = await Hive.openBox(HiveBoxNames.attempts);
        await attempts.put('a1', 'keep-attempt');

        final failing = _FailingReadService(HiveBoxNames.attempts);
        final result = await failing.clearStudyData();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Could not clear study data:'));
        expect(result.error, contains('injected read failure'));
        expect(result.error, isNot(contains('failed to clear')));
        // Nothing was cleared: the snapshot failure happened first.
        expect(attempts.toMap(), {'a1': 'keep-attempt'});
      });
    });

    group('purgeBackupFiles', () {
      Directory documentsDir() =>
          Directory(path.join(tempDir.path, 'documents'));

      test(
        'deletes every auto-backup generation and keeps other files (#3715)',
        () async {
          final docs = documentsDir();
          await docs.create(recursive: true);
          final backups = [
            File(path.join(docs.path, 'studyking_backup.skbak')),
            File(path.join(docs.path, 'studyking_backup.1.skbak')),
            File(path.join(docs.path, 'studyking_backup.2.skbak')),
            File(path.join(docs.path, 'studyking_backup.json')),
          ];
          for (final file in backups) {
            await file.writeAsBytes([1, 2, 3]);
          }
          final unrelated = File(path.join(docs.path, 'notes.txt'));
          await unrelated.writeAsString('keep me');

          final result = await service.purgeBackupFiles();

          expect(result.isSuccess, isTrue);
          for (final file in backups) {
            expect(await file.exists(), isFalse, reason: file.path);
          }
          expect(
            await unrelated.exists(),
            isTrue,
            reason: 'only the auto-backup slot is purged',
          );
        },
      );

      test('succeeds when no backup file exists', () async {
        final result = await service.purgeBackupFiles();

        expect(result.isSuccess, isTrue);
      });

      test(
        'removes stale staging directories holding plaintext fragments',
        () async {
          final docs = documentsDir();
          await docs.create(recursive: true);
          final stale = Directory(
            path.join(docs.path, '.studyking-backup-killed'),
          );
          await stale.create();
          await File(
            path.join(stale.path, 'backup'),
          ).writeAsString('{"plaintext":true}');

          final result = await service.purgeBackupFiles();

          expect(result.isSuccess, isTrue);
          expect(await stale.exists(), isFalse);
        },
      );

      test(
        'returns a failure instead of throwing when the directory is unavailable',
        () async {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(pathChannel, (MethodCall call) async {
                throw PlatformException(code: 'unavailable');
              });

          final result = await service.purgeBackupFiles();

          expect(result.isFailure, isTrue);
          expect(result.error, contains('Could not purge backup files'));
        },
      );
    });

    group('clearStorageKey', () {
      test('deletes the Hive data key and the encrypted box files', () async {
        const storage = HiveInitializer.dataKeyStorage;
        const keyName = 'studyking_data_key_v1';
        final originalKey = await storage.read(key: keyName);
        addTearDown(() async {
          if (originalKey == null) {
            await storage.delete(key: keyName);
          } else {
            await storage.write(key: keyName, value: originalKey);
          }
        });

        final box = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
        await box.put('sentinel', 'value');
        expect(await storage.read(key: keyName), isNotNull);

        final result = await service.clearStorageKey();

        expect(result.isSuccess, isTrue);
        expect(await storage.read(key: keyName), isNull);
        expect(Hive.isBoxOpen(HiveBoxNames.settings), isFalse);
        expect(await Hive.boxExists(HiveBoxNames.settings), isFalse);
      });
    });

    group('collectAllBoxData sensitive-box exclusion', () {
      test(
        'excluded export omits profile PII and settings credentials but keeps preferences',
        () async {
          final settings = await Hive.openBox(HiveBoxNames.settings);
          await settings.put('fontSize', 18.0);
          await settings.put('apiKey', 'sk-secret');
          final profile = await Hive.openBox(HiveBoxNames.profile);
          await profile.put('current_profile', 'p1');
          await profile.put('p1', {
            'id': 'p1',
            'name': 'Ada Lovelace',
            'studentId': 'student-1',
            'learningGoal': 'Master analysis',
          });
          final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
          await sessions.put(1, '{"id":"session-1"}');

          final full = service.collectAllBoxData().data!.boxData;
          expect(full[HiveBoxNames.settings], isNotEmpty);
          expect(full[HiveBoxNames.profile], isNotEmpty);
          expect(full[HiveBoxNames.sessions], hasLength(1));

          final redacted = service
              .collectAllBoxData(excludeSensitive: true)
              .data!
              .boxData;
          expect(redacted.containsKey(HiveBoxNames.profile), isFalse);
          // The settings box survives with its preferences: dropping it reset
          // theme, font, accessibility and prep budget on restore (#2077).
          final settingsRecords = redacted[HiveBoxNames.settings]!;
          expect(
            settingsRecords.any((record) => record['_backupKey'] == 'fontSize'),
            isTrue,
          );
          expect(
            settingsRecords.any((record) => record['_backupKey'] == 'apiKey'),
            isFalse,
          );
          // Non-sensitive study data is still backed up.
          expect(redacted[HiveBoxNames.sessions], hasLength(1));

          // The exported archive itself contains no profile field values and
          // no credential material.
          final exported = await service.exportAllData(
            boxData: redacted,
            compress: false,
          );
          final payload = File(exported.data!).readAsStringSync();
          expect(payload.contains('Ada Lovelace'), isFalse);
          expect(payload.contains('student-1'), isFalse);
          expect(payload.contains('Master analysis'), isFalse);
          expect(payload.contains('sk-secret'), isFalse);
        },
      );

      test('automatic backup leaves the profile PII box out', () async {
        final profile = await Hive.openBox(HiveBoxNames.profile);
        await profile.put('current_profile', 'p1');
        await profile.put('p1', {'id': 'p1', 'name': 'Ada Lovelace'});
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put('fontSize', 18.0);

        final automatic = service.collectAutoBackupBoxData().data!;
        expect(automatic.boxData.containsKey(HiveBoxNames.profile), isFalse);
        expect(automatic.boxData[HiveBoxNames.settings], isNotEmpty);
      });

      test('clears the web scraper cache along with study data', () async {
        final cache = await Hive.openBox<Map>(HiveBoxNames.webScraperCache);
        await cache.put('https://example.com', {
          'content': 'cached page',
          'expiresAt': DateTime.now().millisecondsSinceEpoch,
        });

        final result = await service.clearStudyData();

        expect(result.error, isNull);
        expect(cache.isEmpty, isTrue);
      });
    });

    group('settings and mastery-improvement backup round trip', () {
      void ensureBackupAdapters() {
        if (!Hive.isAdapterRegistered(4)) {
          Hive.registerAdapter(SettingsBoxAdapter());
        }
        if (!Hive.isAdapterRegistered(31)) {
          Hive.registerAdapter(MasteryImprovementMetricAdapter());
        }
      }

      Object? productionDeserialize(
        String boxName,
        Map<String, dynamic> record,
      ) {
        if (boxName == HiveBoxNames.masteryImprovementMetrics) {
          return DataBackupService.decodeMasteryMetricRecord(record);
        }
        if (boxName == HiveBoxNames.settings) {
          return DataBackupService.decodeSettingsRecord(record);
        }
        return record;
      }

      MasteryImprovementMetric buildMetric({
        required String key,
        Map<String, dynamic>? metadata,
      }) {
        return MasteryImprovementMetric(
          date: DateTime.utc(2026, 3, 4, 5, 6, 7),
          studentId: 'student-$key',
          topicId: 'topic-$key',
          previousAccuracy: 0.5,
          currentAccuracy: 0.8,
          accuracyDelta: 0.3,
          previousMasteryLevel: 0.4,
          currentMasteryLevel: 0.7,
          previousLevel: MasteryLevel.browsing,
          currentLevel: MasteryLevel.developing,
          metadata: metadata,
        );
      }

      test('tags typed records and restores them with deep equality', () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        final metrics = await Hive.openBox<MasteryImprovementMetric>(
          HiveBoxNames.masteryImprovementMetrics,
        );

        await settings.put(
          'settings',
          SettingsBox(themeMode: 2, fontSize: 18.0, selectedModel: 'model-x'),
        );
        const caps = {
          'pdf_ingestion': 500,
          'question_variants': 200,
          'lesson_prep': 1200,
          'embeddings': 800,
          'background': 300,
        };
        await settings.put('prepBudgetCaps', caps);
        await settings.put('prepBudgetEnabled', false);
        await settings.put('prepBudgetQuietStart', 22);
        await settings.put('prepBudgetQuietEnd', 7);
        await settings.put('llmProvider', 'openRouter');
        await settings.put('dailyCapMinutes', 45);
        await metrics.put(
          'm1',
          buildMetric(key: 'm1', metadata: {'source': 'test'}),
        );
        await metrics.put('m2', buildMetric(key: 'm2'));

        final data = service.collectAllBoxData().data!.boxData;
        final settingsRecords = data[HiveBoxNames.settings]!;
        expect(
          settingsRecords.firstWhere(
            (r) => r['_backupKey'] == 'settings',
          )[DataBackupService.backupRecordTypeKey],
          DataBackupService.settingsBoxRecordType,
        );
        final capsRecord = settingsRecords.firstWhere(
          (r) => r['_backupKey'] == 'prepBudgetCaps',
        );
        expect(
          capsRecord.containsKey(DataBackupService.backupRecordTypeKey),
          isFalse,
        );
        expect(data[HiveBoxNames.masteryImprovementMetrics]!, hasLength(2));
        expect(
          data[HiveBoxNames.masteryImprovementMetrics]!.first[DataBackupService
              .backupRecordTypeKey],
          DataBackupService.masteryMetricRecordType,
        );

        final exported = await service.exportAllData(boxData: data);
        expect(exported.isSuccess, isTrue);

        await settings.clear();
        await metrics.clear();

        final restored = await service.restoreData(exported.data!);
        expect(restored.isSuccess, isTrue);
        final applied = await service.applyRestore(
          restored.data!,
          merge: false,
          deserialize: productionDeserialize,
        );
        expect(applied.error, isNull);

        expect(settings.get('prepBudgetCaps'), equals(caps));
        expect(settings.get('prepBudgetEnabled'), isFalse);
        expect(settings.get('prepBudgetQuietStart'), 22);
        expect(settings.get('prepBudgetQuietEnd'), 7);
        expect(settings.get('llmProvider'), 'openRouter');
        expect(settings.get('dailyCapMinutes'), 45);
        final restoredSettings = Map<String, dynamic>.from(
          settings.get('settings') as Map,
        );
        expect(restoredSettings['themeMode'], 2);
        expect(restoredSettings['fontSize'], 18.0);
        expect(restoredSettings['selectedModel'], 'model-x');
        expect(
          restoredSettings.containsKey(DataBackupService.backupRecordTypeKey),
          isFalse,
        );

        final restoredMetric = metrics.get('m1');
        expect(restoredMetric, isA<MasteryImprovementMetric>());
        expect(restoredMetric!.studentId, 'student-m1');
        expect(restoredMetric.topicId, 'topic-m1');
        expect(
          restoredMetric.date.millisecondsSinceEpoch,
          DateTime.utc(2026, 3, 4, 5, 6, 7).millisecondsSinceEpoch,
        );
        expect(restoredMetric.previousLevel, MasteryLevel.browsing);
        expect(restoredMetric.currentLevel, MasteryLevel.developing);
        expect(restoredMetric.metadata, {'source': 'test'});
        expect(metrics.get('m2')?.metadata, isNull);
      });

      test('excluding sensitive data restores preferences but no API keys '
          '(#2077)', () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);

        await settings.put(
          'settings',
          SettingsBox(themeMode: 2, fontSize: 18.0),
        );
        const caps = {'lesson_prep': 900, 'pdf_ingestion': 500};
        await settings.put('prepBudgetCaps', caps);
        await settings.put('dailyCapMinutes', 45);
        await settings.put('apiKey', 'sk-live-secret');
        await settings.put('backupApiKey', 'sk-backup-secret');
        await settings.put('apiKey_openai', 'sk-openai-secret');

        final data = service.collectAllBoxData().data!.boxData;
        DataBackupService.stripSensitiveSettings(data);
        final exported = await service.exportAllData(boxData: data);
        expect(exported.isSuccess, isTrue);

        await settings.clear();

        final restored = await service.restoreData(exported.data!);
        expect(restored.isSuccess, isTrue);
        final applied = await service.applyRestore(
          restored.data!,
          merge: false,
          deserialize: productionDeserialize,
        );
        expect(applied.error, isNull);

        // Credentials are gone...
        expect(settings.get('apiKey'), isNull);
        expect(settings.get('backupApiKey'), isNull);
        expect(settings.get('apiKey_openai'), isNull);
        // ...while every non-secret preference survives the round trip.
        expect(settings.get('prepBudgetCaps'), equals(caps));
        expect(settings.get('dailyCapMinutes'), 45);
        final restoredSettings = Map<String, dynamic>.from(
          settings.get('settings') as Map,
        );
        expect(restoredSettings['themeMode'], 2);
        expect(restoredSettings['fontSize'], 18.0);
      });

      test(
        'handles untagged legacy backups without corrupting raw maps',
        () async {
          ensureBackupAdapters();
          await Hive.openBox(HiveBoxNames.settings);
          await Hive.openBox<MasteryImprovementMetric>(
            HiveBoxNames.masteryImprovementMetrics,
          );

          final legacySettingsPayload = SettingsBox(
            themeMode: 1,
            fontSize: 20.0,
          ).toJson();
          final legacyMetric = buildMetric(key: 'legacy').toJson();
          final applied = await service.applyRestore(
            {
              HiveBoxNames.settings: [
                {'_backupKey': 'settings', ...legacySettingsPayload},
                {'_backupKey': 'prepBudgetCaps', 'lesson_prep': 900},
              ],
              HiveBoxNames.masteryImprovementMetrics: [
                {'_backupKey': 'm1', ...legacyMetric},
              ],
            },
            merge: false,
            deserialize: productionDeserialize,
          );

          expect(applied.error, isNull);
          final settings = Hive.box(HiveBoxNames.settings);
          expect(settings.get('prepBudgetCaps'), equals({'lesson_prep': 900}));
          final restoredSettings = Map<String, dynamic>.from(
            settings.get('settings') as Map,
          );
          expect(restoredSettings['themeMode'], 1);
          expect(restoredSettings['fontSize'], 20.0);
          final metrics = Hive.box<MasteryImprovementMetric>(
            HiveBoxNames.masteryImprovementMetrics,
          );
          expect(metrics.get('m1'), isA<MasteryImprovementMetric>());
          expect(metrics.get('m1')?.studentId, 'student-legacy');
        },
      );

      test(
        'auto-backup keeps settings and prep budget and drops bookkeeping',
        () async {
          ensureBackupAdapters();
          final settings = await Hive.openBox(HiveBoxNames.settings);
          await settings.clear();
          const caps = {'pdf_ingestion': 500, 'lesson_prep': 1200};
          await settings.put(
            'settings',
            SettingsBox(
              themeMode: 2,
              fontSize: 18.0,
              studyRemindersEnabled: false,
              dailyReminderEnabled: false,
              weeklyDigestEnabled: false,
            ),
          );
          await settings.put('prepBudgetCaps', caps);
          await settings.put('prepBudgetEnabled', false);
          await settings.put(
            DataBackupService.lastAutoBackupDateKey,
            '2026-01-01T00:00:00.000',
          );
          await settings.put(
            DataBackupService.lastAutoBackupPathKey,
            '/old/backup.skbak',
          );
          await settings.put('apiKey', 'legacy-secret');

          final autoBackup = service.collectAutoBackupBoxData();
          expect(autoBackup.isSuccess, isTrue);
          final data = autoBackup.data!.boxData;
          final exportedKeys = data[HiveBoxNames.settings]!
              .map((record) => record['_backupKey'])
              .toSet();
          expect(exportedKeys, contains('settings'));
          expect(exportedKeys, contains('prepBudgetCaps'));
          expect(
            exportedKeys,
            isNot(contains(DataBackupService.lastAutoBackupDateKey)),
          );
          expect(
            exportedKeys,
            isNot(contains(DataBackupService.lastAutoBackupPathKey)),
          );
          expect(exportedKeys, isNot(contains('apiKey')));

          final exported = await service.exportAllData(boxData: data);
          expect(exported.isSuccess, isTrue);

          await settings.clear();
          final restored = await service.restoreData(exported.data!);
          expect(restored.isSuccess, isTrue);
          final applied = await service.applyRestore(
            restored.data!,
            merge: false,
            deserialize: productionDeserialize,
          );
          expect(applied.error, isNull);

          // Restoring the auto-backup brings back the preferences and the prep
          // budget instead of resetting them to defaults (#1568).
          final restoredSettings = Map<String, dynamic>.from(
            settings.get('settings') as Map,
          );
          expect(restoredSettings['themeMode'], 2);
          expect(restoredSettings['fontSize'], 18.0);
          expect(restoredSettings['studyRemindersEnabled'], isFalse);
          expect(restoredSettings['dailyReminderEnabled'], isFalse);
          expect(restoredSettings['weeklyDigestEnabled'], isFalse);
          expect(settings.get('prepBudgetCaps'), equals(caps));
          expect(settings.get('prepBudgetEnabled'), isFalse);
          // Bookkeeping and legacy secrets are not resurrected.
          expect(settings.get(DataBackupService.lastAutoBackupDateKey), isNull);
          expect(settings.get(DataBackupService.lastAutoBackupPathKey), isNull);
          expect(settings.get('apiKey'), isNull);
        },
      );

      test(
        'decode merges a partial SettingsBox payload onto current settings',
        () {
          final current = SettingsBox(
            themeMode: 2,
            fontSize: 22.0,
            weeklyDigestEnabled: false,
            ocrMode: 'fast',
            selectedModel: 'current-model',
          ).toJson();

          final decoded = DataBackupService.decodeSettingsRecord({
            DataBackupService.backupRecordTypeKey:
                DataBackupService.settingsBoxRecordType,
            'themeMode': 1,
            'fontSize': 18.0,
          }, currentSettings: current);

          expect(decoded['themeMode'], 1);
          expect(decoded['fontSize'], 18.0);
          // Keys absent from the backup keep their current values instead
          // of being reset to model defaults.
          expect(decoded['weeklyDigestEnabled'], isFalse);
          expect(decoded['ocrMode'], 'fast');
          expect(decoded['selectedModel'], 'current-model');
          expect(
            decoded.containsKey(DataBackupService.backupRecordTypeKey),
            isFalse,
          );
        },
      );

      test(
          'decode tolerates malformed numeric settings values instead of '
          'aborting the restore (#1611)', () {
        final decoded = DataBackupService.decodeSettingsRecord(
          {
            DataBackupService.backupRecordTypeKey:
                DataBackupService.settingsBoxRecordType,
            'fontSize': '16',
            'themeMode': 'dark',
            'dailyReminderHour': <String>[],
            'selectedModel': 'model-x',
          },
          currentSettings: const {},
        );

        expect(decoded['fontSize'], SettingsBox.defaultFontSize);
        expect(decoded['themeMode'], 0);
        expect(decoded['dailyReminderHour'], SettingsBox.defaultDailyReminderHour);
        // The rest of the record still restores.
        expect(decoded['selectedModel'], 'model-x');
      });

      test('restoring a partial settings backup keeps current values for '
          'missing keys', () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put(
          'settings',
          SettingsBox(
            themeMode: 2,
            fontSize: 22.0,
            weeklyDigestEnabled: false,
            ocrMode: 'fast',
          ).toJson(),
        );

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {
                '_backupKey': 'settings',
                DataBackupService.backupRecordTypeKey:
                    DataBackupService.settingsBoxRecordType,
                'themeMode': 1,
              },
            ],
          },
          merge: false,
          deserialize: productionDeserialize,
        );

        expect(applied.error, isNull);
        final restored = Map<String, dynamic>.from(
          settings.get('settings') as Map,
        );
        expect(restored['themeMode'], 1);
        expect(restored['fontSize'], 22.0);
        expect(restored['weeklyDigestEnabled'], isFalse);
        expect(restored['ocrMode'], 'fast');
      });

      test(
          'restore keeps the local endpoint paired with the stored API key '
          '(#828)', () async {
        FlutterSecureStorage.setMockInitialValues({
          'sk_api_key': 'local-secret-key',
          'sk_backup_api_key': 'local-backup-secret',
        });
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put(
          'settings',
          SettingsBox(
            apiBaseUrl: 'https://local.example.com/api',
            selectedModel: 'local-model',
            llmProviderName: 'openRouter',
            backupLlmProviderName: 'openAI',
            backupBaseUrl: 'https://local-backup.example.com/api',
            backupModel: 'local-backup-model',
          ).toJson(),
        );
        // A raw (non-SettingsBox) record in the same box must stay raw: the
        // credential reconciliation may not add settings fields to it.
        const caps = {'lesson_prep': 900};
        await settings.put('prepBudgetCaps', caps);

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {
                '_backupKey': 'settings',
                ...SettingsBox(
                  apiBaseUrl: 'https://backup.example.com/api',
                  selectedModel: 'backup-model',
                  llmProviderName: 'ollama',
                  backupLlmProviderName: 'anthropic',
                  backupBaseUrl: 'https://other-backup.example.com/api',
                  backupModel: 'backup-backup-model',
                  themeMode: 1,
                  fontSize: 20,
                ).toJson(),
              },
              {
                '_backupKey': 'prepBudgetCaps',
                ...caps,
              },
            ],
          },
          merge: false,
          deserialize: productionDeserialize,
        );

        expect(applied.error, isNull);
        final restored =
            Map<String, dynamic>.from(settings.get('settings') as Map);
        // Credential-bound fields stay with the local configuration the
        // stored keys belong to...
        expect(restored['apiBaseUrl'], 'https://local.example.com/api');
        expect(restored['llmProviderName'], 'openRouter');
        expect(restored['selectedModel'], 'local-model');
        expect(restored['backupLlmProviderName'], 'openAI');
        expect(
          restored['backupBaseUrl'],
          'https://local-backup.example.com/api',
        );
        expect(restored['backupModel'], 'local-backup-model');
        // ...while non-credential settings still come from the backup.
        expect(restored['themeMode'], 1);
        expect(restored['fontSize'], 20.0);
        // The raw record is untouched, not replaced by a SettingsBox map.
        expect(settings.get('prepBudgetCaps'), equals(caps));
        // The stored keys are untouched and still paired with the local
        // endpoints, never sent to the backup's endpoints (#828).
        expect(
          (await SecureApiKeyService().getApiKey()).data,
          'local-secret-key',
        );
        expect(
          (await SecureApiKeyService().getBackupApiKey()).data,
          'local-backup-secret',
        );
      });

      test(
          'restore keeps the local endpoint for legacy per-key settings '
          'records (#828)', () async {
        FlutterSecureStorage.setMockInitialValues({
          'sk_api_key': 'local-secret-key',
        });
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put('apiBaseUrl', 'https://local.example.com/api');
        await settings.put('selectedModel', 'local-model');

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {
                '_backupKey': 'apiBaseUrl',
                '_backupValue': 'https://backup.example.com/api',
              },
              {
                '_backupKey': 'selectedModel',
                '_backupValue': 'backup-model',
              },
              {'_backupKey': 'themeMode', '_backupValue': 2},
            ],
          },
          merge: false,
          deserialize: productionDeserialize,
        );

        expect(applied.error, isNull);
        expect(settings.get('apiBaseUrl'), 'https://local.example.com/api');
        expect(settings.get('selectedModel'), 'local-model');
        // Non-credential raw records still restore normally.
        expect(settings.get('themeMode'), 2);
        // The stored key is untouched and still paired with its endpoint.
        expect(
          (await SecureApiKeyService().getApiKey()).data,
          'local-secret-key',
        );
      });

      test(
          'a legacy per-key endpoint is dropped when the local configuration '
          'has no value to pair it with (#828)', () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put('selectedModel', 'local-model');

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {
                '_backupKey': 'apiBaseUrl',
                '_backupValue': 'https://backup.example.com/api',
              },
              {'_backupKey': 'themeMode', '_backupValue': 2},
            ],
          },
          merge: false,
          deserialize: productionDeserialize,
        );

        expect(applied.error, isNull);
        // The local configuration exists but has no endpoint of its own:
        // the backup endpoint is not mixed into it.
        expect(settings.get('apiBaseUrl'), isNull);
        expect(settings.get('themeMode'), 2);
      });

      test(
          'legacy per-key String API key records restore under the #4107 '
          'contract, alongside other settings', () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {'_backupKey': 'apiKey', '_backupValue': 'sk-restored'},
              {'_backupKey': 'backupApiKey', '_backupValue': 'sk-backup'},
              {'_backupKey': 'apiKey_openai', '_backupValue': 'sk-openai'},
              {'_backupKey': 'themeMode', '_backupValue': 2},
            ],
          },
          merge: false,
          deserialize: productionDeserialize,
        );

        expect(applied.error, isNull);
        // Master's settings-box restore contract (#4107) explicitly accepts
        // String legacy credential records; only non-String values reject the
        // restore so the startup credential migration cannot crash on them.
        expect(settings.get('apiKey'), 'sk-restored');
        expect(settings.get('backupApiKey'), 'sk-backup');
        expect(settings.get('apiKey_openai'), 'sk-openai');
        expect(settings.get('themeMode'), 2);
      });

      test(
          'a restored payload cannot mix a backup credential field into '
          'the kept local configuration (#828)', () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put(
          'settings',
          SettingsBox(apiBaseUrl: 'https://local.example.com/api').toJson(),
        );

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {
                '_backupKey': 'settings',
                ...SettingsBox(
                  apiBaseUrl: 'https://backup.example.com/api',
                  selectedModel: 'backup-model',
                  llmProviderName: 'ollama',
                  themeMode: 2,
                ).toJson(),
              },
            ],
          },
          merge: false,
          deserialize: productionDeserialize,
        );

        expect(applied.error, isNull);
        final restored =
            Map<String, dynamic>.from(settings.get('settings') as Map);
        expect(restored['apiBaseUrl'], 'https://local.example.com/api');
        // Backup-only credential fields are not mixed into the kept
        // local configuration: the model default applies instead.
        expect(restored['selectedModel'], '');
        expect(restored['llmProviderName'], 'openRouter');
        expect(restored['themeMode'], 2);
      });

      test(
          'preservesLocalCredentialSettings reflects the stored '
          'configuration (#828)', () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        expect(service.preservesLocalCredentialSettings(), isFalse);

        await settings.put('apiBaseUrl', 'https://local.example.com/api');
        expect(service.preservesLocalCredentialSettings(), isTrue);

        await settings.delete('apiBaseUrl');
        await settings.put(
          'settings',
          SettingsBox(selectedModel: 'local-model').toJson(),
        );
        expect(service.preservesLocalCredentialSettings(), isTrue);
      });
    });

    group('stripSensitiveSettings (#2077)', () {
      test('keeps non-secret records and fields, drops key material', () {
        final boxData = <String, List<Map<String, dynamic>>>{
          HiveBoxNames.settings: [
            {
              '_backupKey': 'settings',
              'themeMode': 2,
              'fontSize': 18.0,
              'apiKey': 'sk-inline',
              'backupApiKey': 'sk-inline-backup',
            },
            {'_backupKey': 'apiKey', '_backupValue': 'sk-default'},
            {'_backupKey': 'backupApiKey', '_backupValue': 'sk-backup'},
            {'_backupKey': 'apiKey_openai', '_backupValue': 'sk-openai'},
            {'_backupKey': 'prepBudgetCaps', 'lesson_prep': 900},
          ],
          HiveBoxNames.subjects: [
            {'id': 'subject-1'},
          ],
        };

        DataBackupService.stripSensitiveSettings(boxData);

        final records = boxData[HiveBoxNames.settings]!;
        expect(records, hasLength(2));
        expect(records.first['_backupKey'], 'settings');
        expect(records.first['themeMode'], 2);
        expect(records.first['fontSize'], 18.0);
        expect(records.first.containsKey('apiKey'), isFalse);
        expect(records.first.containsKey('backupApiKey'), isFalse);
        expect(records.last['_backupKey'], 'prepBudgetCaps');
        // Other boxes are untouched.
        expect(boxData[HiveBoxNames.subjects], hasLength(1));
      });

      test('removes the settings box entirely when only secrets remain', () {
        final boxData = <String, List<Map<String, dynamic>>>{
          HiveBoxNames.settings: [
            {'_backupKey': 'apiKey', '_backupValue': 'sk-default'},
            {'_backupKey': 'apiKey_ollama', '_backupValue': 'sk-ollama'},
          ],
          HiveBoxNames.subjects: [
            {'id': 'subject-1'},
          ],
        };

        DataBackupService.stripSensitiveSettings(boxData);

        expect(boxData.containsKey(HiveBoxNames.settings), isFalse);
        expect(boxData[HiveBoxNames.subjects], hasLength(1));
      });

      test('is a no-op when the export has no settings box', () {
        final boxData = <String, List<Map<String, dynamic>>>{
          HiveBoxNames.subjects: [
            {'id': 'subject-1'},
          ],
        };

        DataBackupService.stripSensitiveSettings(boxData);

        expect(boxData[HiveBoxNames.subjects], hasLength(1));
      });
    });

    group('legacy credential preservation (#1371)', () {
      test(
        'extractLegacyCredentials collects keys from SettingsBox records',
        () {
          final credentials = DataBackupService.extractLegacyCredentials([
            {
              '_backupKey': 'settings',
              'apiKey': 'sk-primary',
              'backupApiKey': 'sk-backup',
              'themeMode': 0,
              'fontSize': 16.0,
              'apiBaseUrl': 'https://openrouter.ai/api/v1',
            },
          ]);
          expect(credentials, {
            'apiKey': 'sk-primary',
            'backupApiKey': 'sk-backup',
          });
        },
      );

      test(
        'extractLegacyCredentials ignores unrelated settings-box records',
        () {
          final credentials = DataBackupService.extractLegacyCredentials([
            {
              '_backupKey': 'apiKey',
              '_backupValue': 'sk-not-a-settings-payload',
            },
            {'_backupKey': 'prepBudgetCaps', 'lesson_prep': 900},
          ]);
          expect(credentials, isEmpty);
        },
      );

      test('extractLegacyCredentials ignores empty values', () {
        final credentials = DataBackupService.extractLegacyCredentials([
          {
            DataBackupService.backupRecordTypeKey:
                DataBackupService.settingsBoxRecordType,
            'apiKey': '',
            'backupApiKey': 'sk-backup',
          },
        ]);
        expect(credentials, {'backupApiKey': 'sk-backup'});
      });

      test('decodeSettingsRecord strips the plaintext keys', () {
        final decoded = DataBackupService.decodeSettingsRecord({
          'apiKey': 'sk-primary',
          'backupApiKey': 'sk-backup',
          'themeMode': 0,
          'fontSize': 16.0,
          'apiBaseUrl': 'https://openrouter.ai/api/v1',
        }, currentSettings: const {});
        expect(decoded.containsKey('apiKey'), isFalse);
        expect(decoded.containsKey('backupApiKey'), isFalse);
        expect(decoded['apiBaseUrl'], 'https://openrouter.ai/api/v1');
      });
    });

    group('settings credential restore contract (#4107)', () {
      Object? decodeSettings(String boxName, Map<String, dynamic> record) =>
          boxName == HiveBoxNames.settings
              ? DataBackupService.decodeSettingsRecord(record)
              : record;

      test(
          'rejects non-String credential records and leaves the box intact',
          () async {
        final settings = await Hive.openBox(HiveBoxNames.settings);
        await settings.put('themeMode', 1);

        // A tampered backup: `_backupValue` scalars for the exact legacy
        // names, and a raw Map record (the shape a Map-valued box entry is
        // exported as) for a per-service prefix key.
        final tampered = <Map<String, dynamic>>[
          {'_backupKey': 'apiKey', '_backupValue': 42},
          {'_backupKey': 'backupApiKey', '_backupValue': true},
          {'_backupKey': 'apiKey_openai', 'x': 1},
        ];
        for (final record in tampered) {
          final applied = await service.applyRestore(
            {
              HiveBoxNames.settings: [record],
            },
            merge: false,
            deserialize: decodeSettings,
          );
          expect(
            applied.isFailure,
            isTrue,
            reason: 'record $record must be rejected',
          );
          expect(settings.get(record['_backupKey'] as String), isNull);
          expect(settings.get('themeMode'), 1);
        }

        // Nothing invalid reached the box, so the next startup's credential
        // migration still succeeds (the reported bug was a TypeError there).
        final repository = SettingsRepository();
        final init = await repository.init();
        expect(init.isSuccess, isTrue, reason: init.error);
      });

      test('still accepts String credential records (legacy restore)',
          () async {
        final settings = await Hive.openBox(HiveBoxNames.settings);

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {'_backupKey': 'apiKey', '_backupValue': 'sk-legacy'},
            ],
          },
          merge: false,
          deserialize: decodeSettings,
        );

        expect(applied.error, isNull);
        expect(settings.get('apiKey'), 'sk-legacy');
      });

      test('restores an int-valued fontSize and the reader returns a double',
          () async {
        final settings = await Hive.openBox(HiveBoxNames.settings);

        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {'_backupKey': 'fontSize', '_backupValue': 16},
            ],
          },
          merge: false,
          deserialize: decodeSettings,
        );

        expect(applied.error, isNull);
        expect(settings.get('fontSize'), 16);

        // The reader is num-safe (as num? -> toDouble), so an integer in a
        // backup must not brick startup either.
        final repository = SettingsRepository();
        final init = await repository.init();
        expect(init.isSuccess, isTrue, reason: init.error);
        final settingsResult = await repository.getSettings();
        expect(settingsResult.data!.fontSize, 16.0);
      });
    });

    group('restoreData', () {
      test('restores data from a valid backup file', () async {
        final exportResult = await service.exportAllData(
          boxData: {
            'attempts': [
              {'id': 'a1', 'score': 85},
              {'id': 'a2', 'score': 92},
            ],
          },
        );

        final restoreResult = await service.restoreData(exportResult.data!);

        expect(restoreResult.isSuccess, isTrue);
        expect(restoreResult.data, isA<Map>());
        expect(restoreResult.data!.containsKey('attempts'), isTrue);
        expect(restoreResult.data!['attempts']!.length, equals(2));
      });

      test('restores data with correct field types', () async {
        final now = DateTime.now().toIso8601String();
        final exportResult = await service.exportAllData(
          boxData: {
            'metrics': [
              {'name': 'accuracy', 'value': 0.85, 'timestamp': now},
            ],
          },
        );

        final restoreResult = await service.restoreData(exportResult.data!);

        expect(restoreResult.isSuccess, isTrue);
        final metrics = restoreResult.data!['metrics']!;
        expect(metrics[0]['name'], equals('accuracy'));
        expect(metrics[0]['value'], equals(0.85));
        expect(metrics[0]['timestamp'], equals(now));
      });

      test('returns failure for non-existent file', () async {
        final result = await service.restoreData('/nonexistent/path.json');

        expect(result.isFailure, isTrue);
      });

      test('returns failure for invalid JSON file', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/bad.json');
        await badFile.writeAsString('not json at all');

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('returns failure for missing version field', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/no_version.json');
        await badFile.writeAsString(
          jsonEncode({
            'exportedAt': DateTime.now().toIso8601String(),
            'boxes': {},
          }),
        );

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('returns failure for missing exportedAt field', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/no_exported.json');
        await badFile.writeAsString(jsonEncode({'version': 1, 'boxes': {}}));

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('returns failure for missing boxes field', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/no_boxes.json');
        await badFile.writeAsString(
          jsonEncode({
            'version': 1,
            'exportedAt': DateTime.now().toIso8601String(),
          }),
        );

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('re-imported data matches exported data', () async {
        final originalData = {
          'questions': [
            {'q': 'What?', 'a': 'Answer'},
          ],
          'progress': [
            {'topic': 'math', 'pct': 75},
          ],
        };

        final exportResult = await service.exportAllData(boxData: originalData);
        final restoreResult = await service.restoreData(exportResult.data!);

        expect(restoreResult.isSuccess, isTrue);
        expect(
          restoreResult.data!['questions']!,
          equals(originalData['questions']),
        );
        expect(
          restoreResult.data!['progress']!,
          equals(originalData['progress']),
        );
      });

      test(
        'rejects a backup whose declared size exceeds the compressed '
        'limit before reading it, while the default service restores it',
        () async {
          final exportResult = await service.exportAllData(
            boxData: {
              'attempts': [
                {'id': 'a1', 'score': 85},
              ],
            },
          );
          expect(exportResult.isSuccess, isTrue);
          final file = File(exportResult.data!);
          final tinyLimit = DataBackupService(
            maxCompressedBackupBytes: 10,
            maxDecompressedBackupBytes: 1024 * 1024,
          );

          final rejected = await tinyLimit.restoreData(file.path);

          expect(rejected.isFailure, isTrue);
          expect(rejected.error, DataBackupService.backupTooLarge);
          // The same file is a legitimate backup below the default limit.
          final accepted = await service.restoreData(file.path);
          expect(accepted.isSuccess, isTrue);
        },
      );

      test('rejects a gzip bomb whose decompressed payload exceeds the '
          'decompressed limit during decoding', () async {
        final payload = jsonEncode({
          'version': 2,
          'exportedAt': DateTime.now().toIso8601String(),
          'boxes': {
            'attempts': [
              {'blob': 'a' * 100000},
            ],
          },
        });
        final compressed = gzip.encode(utf8.encode(payload));
        expect(
          compressed.length,
          lessThan(100000),
          reason: 'fixture must be a small compressed file',
        );
        final tempDir = Directory.systemTemp.createTempSync('backup_bomb_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final bombFile = File('${tempDir.path}/bomb.skbak');
        await bombFile.writeAsBytes(compressed);
        final limited = DataBackupService(
          maxCompressedBackupBytes: 1024 * 1024,
          maxDecompressedBackupBytes: 1024,
        );

        final rejected = await limited.restoreData(bombFile.path);

        expect(rejected.isFailure, isTrue);
        expect(rejected.error, DataBackupService.backupTooLarge);
      });

      test('rejects an oversized plain JSON backup by declared size', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_big_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final bigFile = File('${tempDir.path}/big.json');
        await bigFile.writeAsString(
          jsonEncode({
            'version': 1,
            'exportedAt': DateTime.now().toIso8601String(),
            'boxes': {
              'attempts': [
                {'blob': 'a' * 5000},
              ],
            },
          }),
        );
        final limited = DataBackupService(
          maxCompressedBackupBytes: 1024 * 1024,
          maxDecompressedBackupBytes: 1024,
        );

        final rejected = await limited.restoreData(bigFile.path);

        expect(rejected.isFailure, isTrue);
        expect(rejected.error, DataBackupService.backupTooLarge);
      });

      test('round-trip preserves data integrity', () async {
        final data = {
          'users': [
            {
              'id': 'u1',
              'name': 'Alice',
              'scores': [95, 87, 92],
            },
          ],
        };

        final exportResult = await service.exportAllData(boxData: data);
        final restoreResult = await service.restoreData(exportResult.data!);

        final users = restoreResult.data!['users']!;
        expect(users[0]['id'], equals('u1'));
        expect(users[0]['name'], equals('Alice'));
        expect((users[0]['scores'] as List).length, equals(3));
      });

      test('exported envelope records the schema version', () async {
        final exported = await service.exportAllData(
          boxData: {},
          compress: false,
        );
        final decoded =
            jsonDecode(await File(exported.data!).readAsString())
                as Map<String, dynamic>;

        expect(decoded['schemaVersion'], DatabaseMigration.currentVersionNum);
      });

      test('refuses a backup from a newer schema without writing', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put('keep', 'original');
        final dir = Directory.systemTemp.createTempSync('backup_schema_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/newer.json');
        await file.writeAsString(
          jsonEncode({
            'version': 1,
            'schemaVersion': DatabaseMigration.currentVersionNum + 1,
            'exportedAt': DateTime.now().toIso8601String(),
            'boxes': {
              HiveBoxNames.sessions: [
                {'_backupKey': 'keep', '_backupValue': 'overwritten'},
              ],
            },
          }),
        );

        final result = await service.restoreData(file.path);

        expect(result.failure?.code, DataFailureCode.invalidBackupFormat);
        expect(result.failure?.params['reason'], 'newer_schema');
        expect(sessions.get('keep'), 'original');
      });

      test('rejects a malformed schema version', () async {
        final dir = Directory.systemTemp.createTempSync('backup_schema_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/malformed.json');
        await file.writeAsString(
          jsonEncode({
            'version': 1,
            'schemaVersion': 'two',
            'exportedAt': DateTime.now().toIso8601String(),
            'boxes': <String, dynamic>{},
          }),
        );

        final result = await service.restoreData(file.path);

        expect(result.failure?.code, DataFailureCode.invalidBackupFormat);
      });
    });

    group('backup rotation (#1487)', () {
      File generationOf(String newestPath, int generation) {
        final extension = path.extension(newestPath);
        final base = path.basenameWithoutExtension(newestPath);
        return File(
          path.join(
            File(newestPath).parent.path,
            '$base.$generation$extension',
          ),
        );
      }

      test(
        'keeps the documented generations and the oldest still restores',
        () async {
          final payloads = <Map<String, List<Map<String, dynamic>>>>[
            {
              'box': [
                {'id': 'first'},
              ],
            },
            {
              'box': [
                {'id': 'second'},
              ],
            },
            {
              'box': [
                {'id': 'third'},
              ],
            },
          ];
          late String newestPath;
          for (final payload in payloads) {
            final exported = await service.exportAllData(boxData: payload);
            expect(exported.error, isNull);
            newestPath = exported.data!;
          }

          expect(File(newestPath).existsSync(), isTrue);
          expect(generationOf(newestPath, 1).existsSync(), isTrue);
          expect(generationOf(newestPath, 2).existsSync(), isTrue);
          expect(
            generationOf(
              newestPath,
              DataBackupService.backupRetentionCount,
            ).existsSync(),
            isFalse,
          );

          // The oldest generation is the first backup and still restores.
          final oldest = await service.restoreData(
            generationOf(newestPath, 2).path,
          );
          expect(oldest.error, isNull);
          expect(oldest.data!['box'], payloads[0]['box']);
        },
      );

      test(
        'a fourth export keeps only the documented retention count',
        () async {
          final payloads = <Map<String, List<Map<String, dynamic>>>>[
            for (final id in ['one', 'two', 'three', 'four'])
              {
                'box': [
                  {'id': id},
                ],
              },
          ];
          for (final payload in payloads) {
            expect(
              (await service.exportAllData(boxData: payload)).error,
              isNull,
            );
          }

          final newestPath = path.join(tempDir.path, 'studyking_backup.skbak');
          expect(generationOf(newestPath, 3).existsSync(), isFalse);

          // The oldest kept generation is now the second backup.
          final oldest = await service.restoreData(
            generationOf(newestPath, 2).path,
          );
          expect(oldest.data!['box'], payloads[1]['box']);

          final newest = await service.restoreData(newestPath);
          expect(newest.data!['box'], payloads[3]['box']);
        },
      );

      test('a custom filename does not rotate', () async {
        await service.exportAllData(boxData: {}, filename: 'custom');
        await service.exportAllData(boxData: {}, filename: 'custom');

        final custom = path.join(tempDir.path, 'custom.skbak');
        expect(File(custom).existsSync(), isTrue);
        expect(
          File(path.join(tempDir.path, 'custom.1.skbak')).existsSync(),
          isFalse,
        );
      });
    });

    group('listLocalBackupGenerations (#3772)', () {
      late Directory backupDir;

      setUp(() async {
        backupDir = await Directory.systemTemp.createTemp(
          'studyking_local_backups_',
        );
      });

      tearDown(() async {
        if (await backupDir.exists()) await backupDir.delete(recursive: true);
      });

      Future<File> writeBackup(String name, DateTime modified) async {
        final file = File(path.join(backupDir.path, name));
        await file.writeAsString('backup');
        await file.setLastModified(modified);
        return file;
      }

      test('lists the default slot and its generations newest first', () async {
        final newest = DateTime.utc(2026, 12, 20, 10);
        final middle = newest.subtract(const Duration(hours: 1));
        final oldest = newest.subtract(const Duration(hours: 2));
        // Written out of order so the result cannot come from listing order.
        await writeBackup('studyking_backup.2.skbak', oldest);
        await writeBackup('studyking_backup.skbak', newest);
        await writeBackup('studyking_backup.1.json', middle);

        final result = await service.listLocalBackupGenerations(
          directory: backupDir,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((backup) => backup.name), [
          'studyking_backup.skbak',
          'studyking_backup.1.json',
          'studyking_backup.2.skbak',
        ]);
        expect(
          result.data!.first.path,
          path.join(backupDir.path, 'studyking_backup.skbak'),
        );
      });

      test('ignores unrelated files and staging directories', () async {
        final modified = DateTime.utc(2026, 12, 20);
        await writeBackup('studyking_backup.skbak', modified);
        await writeBackup('notes.json', modified);
        await writeBackup('studyking_backup_old.skbak', modified);
        await writeBackup('my_studyking_backup.1.skbak', modified);
        await Directory(path.join(backupDir.path, '.studyking-backup-killed'))
            .create();

        final result = await service.listLocalBackupGenerations(
          directory: backupDir,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((backup) => backup.name), [
          'studyking_backup.skbak',
        ]);
      });

      test('missing directory lists as empty instead of failing', () async {
        final missing = Directory(path.join(backupDir.path, 'gone'));

        final result = await service.listLocalBackupGenerations(
          directory: missing,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });
    });

    group('owner reassignment (#4024)', () {
      test('moves only the owner and unowned records', () {
        final data = {
          'mastery_states': <Map<String, dynamic>>[
            {'studentId': 'a', 'topicId': 't1'},
            {'studentId': 'a', 'topicId': 't2'},
            {'studentId': 'b', 'topicId': 't1'},
            {'studentId': '', 'topicId': 't3'},
            {'topicId': 't4'},
          ],
        };

        final owner = DataBackupService.backupOwnerId(data);
        DataBackupService.reassignOwner(data, ownerId: owner!, currentId: 'c');

        expect(owner, 'a');
        expect(data['mastery_states']!.map((r) => r['studentId']), [
          'c',
          'c',
          'b',
          'c',
          null,
        ]);
      });

      test('a backup without any student id has no owner', () {
        expect(
          DataBackupService.backupOwnerId({
            'subjects': [
              {'id': 's1'},
            ],
          }),
          isNull,
        );
      });
    });

    group('embedded student id remap (#1600)', () {
      test(
        'restored focus sessions are readable by the current student',
        () async {
          final focusSessions = await Hive.openBox<String>(
            HiveBoxNames.focusSessions,
          );
          final oldSession = FocusSession(
            id: 'session-1',
            studentId: 'old-student',
            startTime: DateTime.utc(2026, 12, 15, 10),
            durationMinutes: 30,
            questionsAnswered: 4,
            correctAnswers: 3,
          );
          await focusSessions.put(
            oldSession.id,
            jsonEncode(oldSession.toJson()),
          );

          final data = service.collectAllBoxData().data!.boxData;
          await focusSessions.clear();

          final applied = await service.applyRestore(
            data,
            merge: false,
            deserialize: (_, record) => record,
            studentIdRemap: (
              previousId: 'old-student',
              currentId: 'new-student',
            ),
          );
          expect(applied.error, isNull);

          final repository = FocusSessionRepository()..attachBox(focusSessions);
          final latest = await repository.getLatest('new-student');
          expect(latest.data!.data, isNotNull);
          expect(latest.data!.data!.id, 'session-1');
          expect(latest.data!.data!.studentId, 'new-student');

          // The old identity no longer owns the session.
          final oldLatest = await repository.getLatest('old-student');
          expect(oldLatest.data!.data, isNull);
        },
      );

      test('cross-device restore remaps badge ids to the current student',
          () async {
        if (!Hive.isAdapterRegistered(8)) {
          Hive.registerAdapter(BadgeModelAdapter());
        }
        final badges = await Hive.openBox<BadgeModel>(HiveBoxNames.badges);

        const remap = (
          previousId: 'old-student',
          currentId: 'current-student',
        );
        // A definition id that itself contains '_' - the codec treats the
        // known student id as the authoritative suffix.
        const definitionId = 'streak_7';
        final oldId = BadgeIdCodec.encode(definitionId, 'old-student');
        final result = await service.applyRestore(
          {
            HiveBoxNames.badges: [
              {
                '_backupKey': oldId,
                'id': oldId,
                'studentId': 'old-student',
                'name': 'Week Streak',
                'description': 'Studied 7 days in a row!',
                'iconName': 'emoji_events',
                'category': 'milestone',
                'unlockedAt': '2026-01-01T00:00:00.000',
              },
            ],
          },
          merge: false,
          deserialize: (_, record) => BadgeModel.fromJson(record),
          studentIdRemap: remap,
        );

        expect(result.error, isNull);
        final expectedId = BadgeIdCodec.encode(definitionId, 'current-student');
        final restored = badges.get(expectedId);
        expect(restored, isNotNull);
        expect(restored!.id, expectedId);
        expect(restored.studentId, 'current-student');
        expect(badges.get(oldId), isNull);
        expect(badges.length, 1);

        // BadgeService dedupes on the composite id via getBadgeMap/hasBadge:
        // the reconciled record must be found there so the badge is not
        // awarded again after the restore (#831).
        final repository = BadgeRepository()..attachBox(badges);
        final badgeMap = await repository.getBadgeMap('current-student');
        expect(badgeMap.isSuccess, isTrue);
        expect(badgeMap.data!.keys, [expectedId]);
        expect(
          (await repository.hasBadge('current-student', definitionId)).data,
          isTrue,
        );
      });
    });
  });

  group('restore error redaction (#4078)', () {
    late DataBackupService service;

    setUp(() {
      service = DataBackupService();
    });

    /// Captures everything [Logger] prints during the test.
    List<String> captureLogs() {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = original);
      return logs;
    }

    File writeFile(String name, String contents) {
      final file = File(path.join(tempDir.path, name));
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      return file..writeAsStringSync(contents);
    }

    const leakyJson =
        '{"boxes": {"attempts": [{"id": "a1", "apiKey": "sk-live-SENTINEL"';

    test('a truncated .json backup returns the format sentinel and never '
        'logs the backup line', () async {
      final logs = captureLogs();
      final file = writeFile('truncated.json', leakyJson);

      final result = await service.restoreData(file.path);

      expect(result.error, DataBackupService.invalidBackupFormat);
      expect(logs.join('\n'), isNot(contains('sk-live-SENTINEL')));
    });

    test(
      'a gzip backup whose payload is not JSON never logs the backup line',
      () async {
        final logs = captureLogs();
        final file = File(path.join(tempDir.path, 'truncated.skbak'));
        addTearDown(() async {
          if (await file.exists()) await file.delete();
        });
        await file.writeAsBytes(GZipEncoder().encode(utf8.encode(leakyJson))!);

        final result = await service.restoreData(file.path);

        // Not a backup envelope: the legacy password path is taken, as before.
        expect(result.error, DataBackupService.passwordRequired);
        expect(logs.join('\n'), isNot(contains('sk-live-SENTINEL')));
      },
    );

    test('a non-object .json payload returns the format sentinel', () async {
      final file = writeFile('list.json', '[1, 2, 3]');

      final result = await service.restoreData(file.path);

      expect(result.error, DataBackupService.invalidBackupFormat);
    });

    test('invalid UTF-8 in a .json backup returns the format sentinel and '
        'never logs the backup bytes', () async {
      final logs = captureLogs();
      final file = File(path.join(tempDir.path, 'invalid_utf8.json'));
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      await file.writeAsBytes([
        ...utf8.encode('{"boxes": {}, "apiKey": "sk-live-SENTINEL"}'),
        0xFF,
      ]);

      final result = await service.restoreData(file.path);

      expect(result.error, DataBackupService.invalidBackupFormat);
      expect(logs.join('\n'), isNot(contains('sk-live-SENTINEL')));
    });

    group('restore journal (#3929)', () {
      test('is persisted before the first target write and cleared after',
          () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        final journalBox = await Hive.openBox(HiveBoxNames.restoreJournal);
        final journalSeen = <bool>[];

        final applied = await _ProbeService(journalSeen).applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'a', 'value': 'A'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record['value'],
        );

        expect(applied.error, isNull);
        expect(sessions.get('a'), 'A');
        expect(journalSeen, isNotEmpty);
        expect(journalSeen, everyElement(isTrue));
        expect(
          journalBox.containsKey(DataBackupService.restoreJournalKey),
          isFalse,
        );
      });

      test('a journal write failure aborts before touching any box', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put('existing', 'kept');

        final result = await _JournalFailService().applyRestore(
          {
            HiveBoxNames.sessions: [
              {'_backupKey': 'a', 'value': 'A'},
            ],
          },
          merge: false,
          deserialize: (_, record) => record['value'],
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('nothing was restored'));
        expect(sessions.get('existing'), 'kept');
        expect(sessions.containsKey('a'), isFalse);
      });

      test('completes an interrupted merge restore from its journal',
          () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        final journalBox = await Hive.openBox(HiveBoxNames.restoreJournal);
        // Simulated kill: the first record was applied, the second was not.
        await sessions.put('a', 'A');
        await sessions.put('untouched', 'U');
        await journalBox.put(DataBackupService.restoreJournalKey, {
          'version': DataBackupService.restoreJournalVersion,
          'phase': 'applying',
          'merge': true,
          'startedAt': '2026-01-01T00:00:00.000Z',
          'boxes': {
            HiveBoxNames.sessions: {'a': 'A', 'b': 'B'},
          },
        });

        final recovered = await DataBackupService().recoverPendingRestore();

        expect(recovered.isSuccess, isTrue);
        expect(recovered.data!.recovered, isTrue);
        expect(recovered.data!.migrationError, isNull);
        expect(sessions.get('a'), 'A');
        expect(sessions.get('b'), 'B');
        expect(sessions.get('untouched'), 'U');
        expect(
          journalBox.containsKey(DataBackupService.restoreJournalKey),
          isFalse,
        );

        // Idempotent: a second launch finds nothing to do.
        final second = await DataBackupService().recoverPendingRestore();
        expect(second.isSuccess, isTrue);
        expect(second.data!.recovered, isFalse);
        expect(sessions.get('b'), 'B');
      });

      test('completes an interrupted overwrite restore and drops stale keys',
          () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        final journalBox = await Hive.openBox(HiveBoxNames.restoreJournal);
        await sessions.put('stale', 'OLD');
        await sessions.put('a', 'A');
        await journalBox.put(DataBackupService.restoreJournalKey, {
          'version': DataBackupService.restoreJournalVersion,
          'phase': 'applying',
          'merge': false,
          'startedAt': '2026-01-01T00:00:00.000Z',
          'boxes': {
            HiveBoxNames.sessions: {'a': 'A', 'b': 'B'},
          },
        });

        final recovered = await DataBackupService().recoverPendingRestore();

        expect(recovered.isSuccess, isTrue);
        expect(sessions.get('a'), 'A');
        expect(sessions.get('b'), 'B');
        expect(sessions.containsKey('stale'), isFalse);
      });

      test('a clean launch with no journal does not touch target boxes',
          () async {
        await Hive.openBox(HiveBoxNames.restoreJournal);
        final counting = _CountingRestoreService();

        final recovered = await counting.recoverPendingRestore();

        expect(recovered.isSuccess, isTrue);
        expect(recovered.data!.recovered, isFalse);
        expect(counting.targetOpens, 0);
      });

      test('a corrupt journal fails explicitly and is kept, not discarded',
          () async {
        final journalBox = await Hive.openBox(HiveBoxNames.restoreJournal);
        await journalBox.put(DataBackupService.restoreJournalKey, {
          'version': DataBackupService.restoreJournalVersion,
          'phase': 'applying',
          'merge': true,
          'boxes': 'not a map',
        });

        final recovered = await DataBackupService().recoverPendingRestore();

        expect(recovered.isFailure, isTrue);
        expect(recovered.error, contains('could not be read'));
        expect(
          journalBox.containsKey(DataBackupService.restoreJournalKey),
          isTrue,
        );
      });

      test('the journal box is never part of an export', () async {
        await Hive.openBox(HiveBoxNames.restoreJournal);
        await Hive.box(HiveBoxNames.restoreJournal).put(
          DataBackupService.restoreJournalKey,
          {
            'boxes': {
              HiveBoxNames.sessions: {'a': 'A'},
            },
          },
        );
        await Hive.openBox<String>(HiveBoxNames.sessions);

        final collected = DataBackupService().collectAllBoxData();

        expect(collected.isSuccess, isTrue);
        expect(
          collected.data!.boxData.containsKey(HiveBoxNames.restoreJournal),
          isFalse,
        );
      });

      test('recovery reruns the post-restore session migration', () async {
        HiveInitializer.registerAdapters();
        final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
        await versions.put('version', DatabaseMigration.currentVersionNum);
        await versions.put(SessionMigrationService.flag, 1);
        final legacy = await Hive.openBox<String>(HiveBoxNames.sessions);
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        final typed = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        await Hive.openBox(HiveBoxNames.settings);
        final journalBox = await Hive.openBox(HiveBoxNames.restoreJournal);
        await legacy.put(
          's1',
          jsonEncode({
            'id': 's1',
            'startTime': '2025-01-01T10:00:00.000Z',
            'plannedDurationMinutes': 25,
          }),
        );
        await journalBox.put(DataBackupService.restoreJournalKey, {
          'version': DataBackupService.restoreJournalVersion,
          'phase': 'applying',
          'merge': true,
          'startedAt': '2026-01-01T00:00:00.000Z',
          'boxes': {
            // themeMode is read `as int` by its consumers, so the settings
            // contract only accepts an int here.
            HiveBoxNames.settings: {'themeMode': 2},
          },
        });

        final recovered = await DataBackupService().recoverPendingRestore();

        expect(recovered.isSuccess, isTrue);
        expect(recovered.data!.migrationError, isNull);
        expect(typed.get('s1'), isA<Session>());
        expect(legacy.containsKey('s1'), isFalse);
        expect(
          journalBox.containsKey(DataBackupService.restoreJournalKey),
          isFalse,
        );
      });

      test('clearing study data discards a pending journal', () async {
        await Hive.openBox<String>(HiveBoxNames.sessions);
        final journalBox = await Hive.openBox(HiveBoxNames.restoreJournal);
        await journalBox.put(DataBackupService.restoreJournalKey, {
          'version': DataBackupService.restoreJournalVersion,
          'phase': 'applying',
          'merge': true,
          'startedAt': '2026-01-01T00:00:00.000Z',
          'boxes': {
            HiveBoxNames.sessions: {'a': 'A'},
          },
        });

        final cleared = await DataBackupService().clearStudyData();

        expect(cleared.isSuccess, isTrue);
        expect(
          journalBox.containsKey(DataBackupService.restoreJournalKey),
          isFalse,
        );
      });
    });
  });
  group('restore conflicts, limits and envelope', () {
    final service = DataBackupService();

    Object? keep(String _, Map<String, dynamic> record) => record;

    for (final merge in [false, true]) {
      for (final ownerFirst in [false, true]) {
        test(
          'reassigned owner colliding with the signed-in student '
          '(merge = $merge, owner first = $ownerFirst) (#4224)',
          () async {
            if (!Hive.isAdapterRegistered(LearningPreferenceAdapter().typeId)) {
              Hive.registerAdapter(LearningPreferenceAdapter());
            }
            final preferences = await Hive.openBox<LearningPreference>(
              HiveBoxNames.learningPreferences,
            );
            final memory = await Hive.openBox<dynamic>(
              HiveBoxNames.agentMemory,
            );
            final rows = [
              {'_backupKey': 'a', 'studentId': 'a', 'preferredBlockType': 'a'},
              {'_backupKey': 'b', 'studentId': 'b', 'preferredBlockType': 'b'},
            ];
            final facts = [
              {'_backupKey': 'agent_profile_a', '_backupValue': 'of a'},
              {'_backupKey': 'agent_profile_b', '_backupValue': 'of b'},
            ];
            final data = {
              HiveBoxNames.learningPreferences: ownerFirst
                  ? rows
                  : rows.reversed.toList(),
              HiveBoxNames.agentMemory: ownerFirst
                  ? facts
                  : facts.reversed.toList(),
            };
            DataBackupService.reassignOwner(data, ownerId: 'a', currentId: 'b');

            final applied = await service.applyRestore(
              data,
              merge: merge,
              deserialize: DataBackupService.decodeBackupRecord,
              studentIdRemap: (previousId: 'a', currentId: 'b'),
            );

            expect(applied.isSuccess, isTrue, reason: applied.errorMessage);
            expect(applied.data!.skippedRecords, 2);
            expect(preferences.keys, ['b']);
            expect(preferences.get('b')!.preferredBlockType, merge ? 'b' : 'a');
            expect(memory.toMap(), {
              'agent_profile_b': merge ? 'of b' : 'of a',
            });
          },
        );
      }
    }

    test('two records of one source still fail an overwrite', () async {
      final memory = await Hive.openBox<dynamic>(HiveBoxNames.agentMemory);

      final applied = await service.applyRestore(
        {
          HiveBoxNames.agentMemory: [
            {'_backupKey': 'agent_profile_x', '_backupValue': 'one'},
            {'_backupKey': 'agent_profile_x', '_backupValue': 'two'},
          ],
        },
        merge: false,
        deserialize: keep,
      );

      expect(applied.isFailure, isTrue);
      expect(memory, isEmpty);
    });

    test('the owner is read from focus session JSON (#4234)', () {
      expect(
        DataBackupService.deriveBackupStudentId({
          HiveBoxNames.focusSessions: [
            {'_backupKey': 's0', '_backupValue': 'not json'},
            {'_backupKey': 's1', '_backupValue': '{"studentId":"B"}'},
          ],
        }),
        'B',
      );
    });

    for (final merge in [false, true]) {
      test('maps using envelope names round trip (merge = $merge) (#2579)',
          () async {
        final settings = await Hive.openBox<dynamic>(HiveBoxNames.settings);
        final stored = {
          '_backupKey': 'mine',
          '_backupValue': 'x',
          '_backupValueType': 'DateTime',
          '_skEscaped:_backupKey': 'y',
          'fontSize': 16,
        };
        await settings.put('layout', stored);
        final file = await service.exportAllData(
          boxData: service.collectAllBoxData().data!.boxData,
        );
        await settings.clear();

        final applied = await service.applyRestore(
          (await service.restoreData(file.data!)).data!,
          merge: merge,
          deserialize: keep,
        );

        expect(applied.error, isNull);
        expect(settings.get('layout'), stored);
      });
    }

    test('excluding sensitive data drops memory and chats (#4233)', () async {
      final memory = await Hive.openBox<dynamic>(HiveBoxNames.agentMemory);
      await memory.put('agent_fact_a_1', 'dyslexia');
      await Hive.openBox<ConversationMessage>(HiveBoxNames.conversations);

      final excluded = service.collectAllBoxData(excludeSensitive: true).data!;
      expect(excluded.boxData.keys, isNot(contains(HiveBoxNames.agentMemory)));
      expect(
        excluded.boxData.keys,
        isNot(contains(HiveBoxNames.conversations)),
      );
      expect(excluded.skippedBoxes, isNot(contains(HiveBoxNames.profile)));
      final full = service.collectAllBoxData().data!;
      expect(full.boxData[HiveBoxNames.agentMemory], hasLength(1));
      // The automatic backup stays a complete disaster copy.
      final auto = service.collectAutoBackupBoxData().data!;
      expect(auto.boxData[HiveBoxNames.agentMemory], hasLength(1));
    });

    group('export never writes a file restore would refuse (#4064)', () {
      final boxData = {
        'attempts': [
          {'id': 'a' * 4000},
        ],
      };

      Future<String?> refusal(
        DataBackupService limited, {
        bool compress = true,
        String? password,
      }) async {
        final previous = await service.exportAllData(boxData: {});
        final before = await File(previous.data!).readAsBytes();

        final result = await limited.exportAllData(
          boxData: boxData,
          compress: compress,
          encryptionPassword: password,
        );

        expect(await File(previous.data!).readAsBytes(), before);
        expect(
          tempDir.listSync().where(
            (e) => path.basename(e.path).startsWith('.studyking-backup'),
          ),
          isEmpty,
        );
        expect(
          File(path.join(tempDir.path, 'studyking_backup.1.skbak'))
              .existsSync(),
          isFalse,
        );
        return result.error;
      }

      test('expanded size over the limit', () async {
        final error = await refusal(
          DataBackupService(maxDecompressedBackupBytes: 1024),
        );
        expect(error, DataBackupService.backupTooLarge);
      });

      test('plain JSON over the limit', () async {
        final error = await refusal(
          DataBackupService(maxDecompressedBackupBytes: 1024),
          compress: false,
        );
        expect(error, DataBackupService.backupTooLarge);
      });

      test('final encrypted file over the limit', () async {
        final error = await refusal(
          DataBackupService(maxCompressedBackupBytes: 100),
          password: 'secret',
        );
        expect(error, DataBackupService.backupTooLarge);
      });

      test('a backup within the limits restores', () async {
        final limited = DataBackupService(
          maxCompressedBackupBytes: 1024,
          maxDecompressedBackupBytes: 8192,
        );
        final file = await limited.exportAllData(boxData: boxData);
        final restored = await limited.restoreData(file.data!);
        expect(restored.data!['attempts'], boxData['attempts']);
      });
    });

    test('every touched box is flushed before success (#1804)', () async {
      await Hive.openBox<String>(HiveBoxNames.sessions);
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      final flushing = _FlushCountingService();

      final applied = await flushing.applyRestore(
        {
          HiveBoxNames.sessions: [
            {'_backupKey': 's', '_backupValue': '{}'},
          ],
          HiveBoxNames.focusSessions: [],
        },
        merge: false,
        deserialize: keep,
      );
      expect(applied.error, isNull);
      expect(flushing.flushed, {
        HiveBoxNames.sessions,
        HiveBoxNames.focusSessions,
      });

      flushing.flushed.clear();
      expect((await flushing.clearStudyData()).isSuccess, isTrue);
      expect(flushing.flushed, {
        HiveBoxNames.sessions,
        HiveBoxNames.focusSessions,
      });
    });
  });

  group('backup box registry (#2392)', () {
    final service = DataBackupService();

    test('openRestoreTarget succeeds for every backup box after startup',
        () async {
      addTearDown(HiveInitializer.closeAll);
      await HiveInitializer.initialize();

      for (final name in HiveBoxNames.allBackupBoxes) {
        expect(
          () => service.openRestoreTarget(name),
          returnsNormally,
          reason: '$name is exported but cannot be restored',
        );
      }
    });

    test('every initialized box is backed up or explicitly excluded',
        () async {
      const exclusions = {
        HiveBoxNames.studentId: 'device-local id, re-linked on restore',
        HiveBoxNames.dbVersion: 'local schema version, rebuilt on restore',
        HiveBoxNames.llmResponseCache: 'disposable cache',
        HiveBoxNames.webScraperCache:
            'temporary page text, cleared on sign-out',
        HiveBoxNames.sessionDrafts: 'in-progress drafts, not backed up',
        HiveBoxNames.restoreJournal:
            'crash-recovery state of a restore, never study data',
      };
      addTearDown(HiveInitializer.closeAll);
      await HiveInitializer.initialize();
      final initialized = <String>{};
      HiveInitializer.visitBoxes(<T>(String name) => initialized.add(name));

      expect(
        initialized,
        {...HiveBoxNames.allBackupBoxes, ...exclusions.keys},
        reason: 'a box added to visitBoxes must be backed up or listed in '
            'the exclusion map, otherwise it silently drops out of every '
            'backup (the #974 drift class)',
      );
    });
  });

}
