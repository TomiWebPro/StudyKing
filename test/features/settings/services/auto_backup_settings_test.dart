import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/settings/services/auto_backup_settings.dart';

void main() {
  late Directory hiveDir;
  late Box box;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('auto_backup_settings_');
    Hive.init(hiveDir.path);
    box = await Hive.openBox(HiveBoxNames.settings);
  });

  tearDown(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  group('AutoBackupSettings.intervalDays', () {
    test('returns 0 when the key is missing', () {
      expect(AutoBackupSettings.intervalDays(box), 0);
    });

    test('returns an int interval unchanged', () async {
      await box.put(AutoBackupSettings.intervalDaysKey, 7);
      expect(AutoBackupSettings.intervalDays(box), 7);
    });

    test('coerces a double interval instead of throwing', () async {
      await box.put(AutoBackupSettings.intervalDaysKey, 7.0);
      expect(AutoBackupSettings.intervalDays(box), 7);
    });

    test('falls back to 0 for a non-numeric value', () async {
      await box.put(AutoBackupSettings.intervalDaysKey, 'weekly');
      expect(AutoBackupSettings.intervalDays(box), 0);
    });
  });

  group('AutoBackupSettings.lastBackupDate', () {
    test('parses an ISO date', () async {
      final date = DateTime.utc(2026, 12, 15, 10, 30);
      await box.put(
        AutoBackupSettings.lastBackupDateKey,
        date.toIso8601String(),
      );
      expect(AutoBackupSettings.lastBackupDate(box), date);
    });

    test('returns null for a malformed date', () async {
      await box.put(AutoBackupSettings.lastBackupDateKey, 'x');
      expect(AutoBackupSettings.lastBackupDate(box), isNull);
    });

    test('returns null for a non-string value', () async {
      await box.put(AutoBackupSettings.lastBackupDateKey, 42);
      expect(AutoBackupSettings.lastBackupDate(box), isNull);
    });
  });

  group('AutoBackupSettings.lastBackupPath', () {
    test('returns a stored path', () async {
      await box.put(
        AutoBackupSettings.lastBackupPathKey,
        '/tmp/studyking_backup.skbak',
      );
      expect(
        AutoBackupSettings.lastBackupPath(box),
        '/tmp/studyking_backup.skbak',
      );
    });

    test('returns null for an empty or non-string value', () async {
      await box.put(AutoBackupSettings.lastBackupPathKey, '');
      expect(AutoBackupSettings.lastBackupPath(box), isNull);
      await box.put(AutoBackupSettings.lastBackupPathKey, 12);
      expect(AutoBackupSettings.lastBackupPath(box), isNull);
    });
  });
}
