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
  String? lastOutputDir;
  Map<String, List<Map<String, dynamic>>>? lastBoxData;

  @override
  Map<String, List<Map<String, dynamic>>> collectAllBoxData() => {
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
      };

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    String? outputDir,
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

  group('runAutoBackupCheck (#2526, #1568)', () {
    test('runs one export and records the date when no backup ever ran',
        () async {
      await settingsBox.put('autoBackupIntervalDays', 1);

      await runAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
      );

      expect(backupService.exportCalls, 1);
      expect(backupService.lastOutputDir, 'persistent');
      // Preferences travel with the backup, only bookkeeping/legacy secrets
      // are stripped (#1568).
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
}
