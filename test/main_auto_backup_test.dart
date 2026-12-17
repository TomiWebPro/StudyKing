import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/main.dart' show runAutoBackupCheck;

/// Backup service fake that records what a check asked it to export.
class _FakeBackupService extends DataBackupService {
  int exportCalls = 0;
  bool shouldFail = false;
  BackupDirectory? lastOutputDir;
  Map<String, List<Map<String, dynamic>>>? lastBoxData;
  List<String> skippedBoxes = const [];

  @override
  Result<BackupSnapshot> collectAllBoxData() => Result.success(
        BackupSnapshot(
          boxData: {
            HiveBoxNames.subjects: [
              {'id': 'subject-1'},
            ],
            HiveBoxNames.settings: [
              {'id': 'settings-record'},
            ],
          },
          skippedBoxes: skippedBoxes,
        ),
      );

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

void main() {
  late Box settingsBox;
  late _FakeBackupService backupService;

  setUp(() async {
    settingsBox = await Hive.openBox(HiveBoxNames.settings);
    await settingsBox.clear();
    backupService = _FakeBackupService();
  });

  tearDown(() async {
    await settingsBox.close();
    await Hive.deleteBoxFromDisk(HiveBoxNames.settings);
  });

  group('runAutoBackupCheck (#2526)', () {
    test('runs one export and records the date when no backup ever ran',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
      expect(backupService.lastOutputDir, BackupDirectory.persistent);
      // The settings box itself is never exported.
      expect(
        backupService.lastBoxData!.containsKey(HiveBoxNames.settings),
        isFalse,
      );
      expect(settingsBox.get('lastAutoBackupDate'), isNotEmpty);
      expect(settingsBox.get('lastAutoBackupPath'), '/tmp/auto_backup.skbak');
    });

    test('treats an unreadable date as due instead of skipping forever',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);
      await settingsBox.put('lastAutoBackupDate', 'not-a-date');

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
      expect(settingsBox.get('lastAutoBackupDate'), isNotEmpty);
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
        'lastAutoBackupDate',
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
        'lastAutoBackupDate',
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
      expect(settingsBox.get('lastAutoBackupDate'), isNull);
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
      expect(settingsBox.get('lastAutoBackupDate'), isNull);

      // The retry is due immediately and succeeds this time.
      backupService.shouldFail = false;
      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 2);
      expect(settingsBox.get('lastAutoBackupDate'), isNotEmpty);
    });
  });
}
