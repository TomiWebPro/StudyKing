import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/main.dart' show runAutoBackupCheck, resetAutoBackupInFlight;

/// Backup service fake that records what a check asked it to export.
class _FakeBackupService extends DataBackupService {
  int exportCalls = 0;
  int collectCalls = 0;
  bool shouldFail = false;
  BackupDirectory? lastOutputDir;
  Map<String, List<Map<String, dynamic>>>? lastBoxData;
  List<String> skippedBoxes = const [];

  @override
  @override
  Result<BackupSnapshot> collectAllBoxData({bool excludeSensitive = false}) {
    collectCalls++;
    return Result.success(
      BackupSnapshot(
        boxData: {
          HiveBoxNames.subjects: [
            {'id': 'subject-1'},
          ],
          HiveBoxNames.settings: [
            {
              '_backupKey': 'settings',
              'themeMode': 1,
              DataBackupService.backupRecordTypeKey:
                  DataBackupService.settingsBoxRecordType,
            },
            {'_backupKey': 'prepBudgetCaps', 'pdf_ingestion': 500},
            {
              '_backupKey': DataBackupService.lastAutoBackupDateKey,
              '_backupValue': '2026-01-01T00:00:00.000',
            },
            {
              '_backupKey': DataBackupService.lastAutoBackupPathKey,
              '_backupValue': '/old/backup.skbak',
            },
            {'_backupKey': 'apiKey', '_backupValue': 'legacy-secret'},
          ],
        },
        skippedBoxes: skippedBoxes,
      ),
    );
  }

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    exportCalls++;
    lastOutputDir = outputDir;
    lastBoxData = boxData;
    if (shouldFail) return Result.failure('simulated export failure');
    return Result.success('/tmp/auto_backup.skbak');
  }
}

/// Settings box whose reads keep working but whose writes always fail, so the
/// timestamp-write failure path can be exercised (#604).
class _ThrowingPutBox implements Box<dynamic> {
  _ThrowingPutBox(this._inner);

  final Box<dynamic> _inner;
  final List<dynamic> putKeys = [];

  @override
  bool get isOpen => _inner.isOpen;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);

  @override
  Future<void> put(dynamic key, dynamic value) async {
    putKeys.add(key);
    throw HiveError('injected settings write failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

/// Backup service whose export stays in flight until the test releases it,
/// so overlapping auto-backup triggers can be started deterministically.
class _BlockingBackupService extends _FakeBackupService {
  final Completer<void> exportStarted = Completer<void>();
  final Completer<void> exportGate = Completer<void>();

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    exportCalls++;
    lastOutputDir = outputDir;
    lastBoxData = boxData;
    if (!exportStarted.isCompleted) exportStarted.complete();
    await exportGate.future;
    return Result.success('/tmp/auto_backup.skbak');
  }
}

void main() {
  late Box settingsBox;
  late _FakeBackupService backupService;

  setUp(() async {
    resetAutoBackupInFlight();
    settingsBox = await Hive.openBox(HiveBoxNames.settings);
    await settingsBox.clear();
    backupService = _FakeBackupService();
  });

  tearDown(() async {
    await settingsBox.close();
    await Hive.deleteBoxFromDisk(HiveBoxNames.settings);
  });

  group('runAutoBackupCheck (#2526, #1568)', () {
    test('runs one export and records the date when no backup ever ran',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
      expect(backupService.lastOutputDir, BackupDirectory.persistent);
      // Preferences travel with the backup; credential material and
      // bookkeeping are stripped (#1568, #2077).
      final settingsRecords =
          backupService.lastBoxData![HiveBoxNames.settings]!;
      final exportedKeys =
          settingsRecords.map((record) => record['_backupKey']).toSet();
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
      expect(
        settingsBox.get(DataBackupService.lastAutoBackupDateKey),
        isNotEmpty,
      );
      expect(
        settingsBox.get(DataBackupService.lastAutoBackupPathKey),
        '/tmp/auto_backup.skbak',
      );
    });

    test('treats an unreadable date as due instead of skipping forever',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      await settingsBox.put(
        DataBackupService.lastAutoBackupDateKey,
        'not-a-date',
      );

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
      expect(
        settingsBox.get(DataBackupService.lastAutoBackupDateKey),
        isNotEmpty,
      );
    });

    test('coerces a double interval instead of disabling auto-backup (#1488)',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 7.0);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
    });

    test('treats a non-string date as never backed up (#1488)', () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      await settingsBox.put('lastAutoBackupDate', 12345);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
    });

    test('does not export while the interval has not elapsed', () async {
      await settingsBox.put('autoBackupIntervalDays', 7);
      await settingsBox.put(
        DataBackupService.lastAutoBackupDateKey,
        DateTime.now().toIso8601String(),
      );

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 0);
    });

    test('exports once the interval has elapsed', () async {
      await settingsBox.put('autoBackupIntervalDays', 7);
      await settingsBox.put(
        DataBackupService.lastAutoBackupDateKey,
        DateTime.now().subtract(const Duration(days: 8)).toIso8601String(),
      );

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
    });

    test('does nothing while auto backup is disabled', () async {
      await settingsBox.put('autoBackupIntervalDays', 0);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 0);
      expect(
        settingsBox.get(DataBackupService.lastAutoBackupDateKey),
        isNull,
      );
    });

    test('aborts when boxes are unavailable instead of writing a partial backup',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      backupService.skippedBoxes = [HiveBoxNames.sessions];

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 0);
      expect(settingsBox.get('lastAutoBackupDate'), isNull);
    });

    test('keeps the date unset after a failed export so the next check retries',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      backupService.shouldFail = true;

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
      expect(
        settingsBox.get(DataBackupService.lastAutoBackupDateKey),
        isNull,
      );

      // The retry is due immediately and succeeds this time.
      backupService.shouldFail = false;
      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 2);
      expect(
        settingsBox.get(DataBackupService.lastAutoBackupDateKey),
        isNotEmpty,
      );
    });
  });

  group('runAutoBackupCheck re-entrancy (#2085)', () {
    test('overlapping triggers share one export', () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      final blocking = _BlockingBackupService();

      final first = runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: blocking,
      );
      await blocking.exportStarted.future;
      // A resume/timer tick while the export is in flight must not start a
      // second one over the same file.
      final second = runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: blocking,
      );

      blocking.exportGate.complete();
      await Future.wait([first, second]);

      expect(blocking.exportCalls, 1);
      expect(settingsBox.get('lastAutoBackupDate'), isNotEmpty);
    });

    test('a later check runs once the in-flight one completes', () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      final blocking = _BlockingBackupService();
      final first = runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: blocking,
      );
      await blocking.exportStarted.future;
      blocking.exportGate.complete();
      await first;

      await settingsBox.put(
        'lastAutoBackupDate',
        DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
      );
      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
    });
  });

  group('timestamp writes (#604)', () {
    test(
        'awaits the stamps path-before-date and stays due after a write failure',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      final throwingBox = _ThrowingPutBox(settingsBox);

      await runAutoBackupCheck(
        settingsBox: throwingBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
      // Path first: the date is the due-predicate, so it is never written
      // when the path could not be persisted.
      expect(throwingBox.putKeys, ['lastAutoBackupPath']);
      expect(settingsBox.get('lastAutoBackupDate'), isNull);
      expect(settingsBox.get('lastAutoBackupPath'), isNull);

      // The failure is handled and the in-flight guard is released, so the
      // next check retries instead of awaiting a completed failing future.
      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 2);
      expect(settingsBox.get('lastAutoBackupDate'), isNotEmpty);
      expect(
        settingsBox.get('lastAutoBackupPath'),
        '/tmp/auto_backup.skbak',
      );
    });
  });

  group('canonical due-predicate (#416, #433)', () {
    test('is due on the next calendar day even when < interval elapsed',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      await settingsBox.put(
        'lastAutoBackupDate',
        DateTime(2026, 1, 1, 23, 30).toIso8601String(),
      );

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
        // 40 minutes later: elapsed-time arithmetic says "not due", but the
        // calendar day changed, so the daily backup is due.
        now: DateTime(2026, 1, 2, 0, 10),
      );

      expect(backupService.exportCalls, 1);
      expect(
        settingsBox.get('lastAutoBackupDate'),
        DateTime(2026, 1, 2, 0, 10).toIso8601String(),
      );
    });

    test('does not export twice within the same calendar day', () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      await settingsBox.put(
        'lastAutoBackupDate',
        DateTime(2026, 1, 2, 0, 5).toIso8601String(),
      );

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
        now: DateTime(2026, 1, 2, 23, 55),
      );

      expect(backupService.exportCalls, 0);
    });

    test('web skips the backup and never advances the stored date', () async {
      await settingsBox.put('autoBackupIntervalDays', 1);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
        isWeb: true,
      );

      expect(backupService.collectCalls, 0);
      expect(backupService.exportCalls, 0);
      expect(settingsBox.get('lastAutoBackupDate'), isNull);
      expect(settingsBox.get('lastAutoBackupPath'), isNull);
    });

    test('web leaves an existing backup date untouched', () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      final lastBackup = DateTime(2026, 1, 1, 8).toIso8601String();
      await settingsBox.put('lastAutoBackupDate', lastBackup);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
        now: DateTime(2026, 1, 5, 9),
        isWeb: true,
      );

      expect(backupService.exportCalls, 0);
      expect(settingsBox.get('lastAutoBackupDate'), lastBackup);
    });
  });
}
