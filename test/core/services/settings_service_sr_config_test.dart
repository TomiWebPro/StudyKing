import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/spaced_repetition_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/settings_service.dart';

void main() {
  group('SettingsService SR interval configuration', () {
    test('returns defaults when the settings box is not open', () {
      expect(Hive.isBoxOpen(HiveBoxNames.settings), isFalse);
      expect(SettingsService.getSrMinIntervalDays(),
          SrConfig.defaultMinIntervalDays);
      expect(SettingsService.getSrMaxIntervalDays(),
          SrConfig.defaultMaxIntervalDays);
      expect(SettingsService.getSrDailyReviewLimit(),
          SrConfig.defaultDailyReviewLimit);
    });

    group('with an open settings box', () {
      late Directory tempDir;

      setUpAll(() async {
        tempDir = Directory.systemTemp.createTempSync('sr_config_test_');
        Hive.init(tempDir.path);
        await Hive.openBox(HiveBoxNames.settings);
      });

      tearDownAll(() async {
        await Hive.box(HiveBoxNames.settings).clear();
        await Hive.close();
        tempDir.deleteSync(recursive: true);
      });

      tearDown(() async {
        await Hive.box(HiveBoxNames.settings).clear();
      });

      test('reads persisted min, max and daily limit', () async {
        final box = Hive.box(HiveBoxNames.settings);
        await box.put(SrConfig.keyMinIntervalDays, 3);
        await box.put(SrConfig.keyMaxIntervalDays, 30);
        await box.put(SrConfig.keyDailyReviewLimit, 5);

        expect(SettingsService.getSrMinIntervalDays(), 3);
        expect(SettingsService.getSrMaxIntervalDays(), 30);
        expect(SettingsService.getSrDailyReviewLimit(), 5);
      });

      test('falls back to defaults when keys are absent', () {
        expect(SettingsService.getSrMinIntervalDays(),
            SrConfig.defaultMinIntervalDays);
        expect(SettingsService.getSrMaxIntervalDays(),
            SrConfig.defaultMaxIntervalDays);
        expect(SettingsService.getSrDailyReviewLimit(),
            SrConfig.defaultDailyReviewLimit);
      });

      test('rejects non-positive min and max intervals', () async {
        final box = Hive.box(HiveBoxNames.settings);
        await box.put(SrConfig.keyMinIntervalDays, 0);
        await box.put(SrConfig.keyMaxIntervalDays, -4);

        expect(SettingsService.getSrMinIntervalDays(),
            SrConfig.defaultMinIntervalDays);
        expect(SettingsService.getSrMaxIntervalDays(),
            SrConfig.defaultMaxIntervalDays);
      });

      test('rejects a negative daily limit', () async {
        final box = Hive.box(HiveBoxNames.settings);
        await box.put(SrConfig.keyDailyReviewLimit, -2);

        expect(SettingsService.getSrDailyReviewLimit(),
            SrConfig.defaultDailyReviewLimit);
      });
    });
  });
}
