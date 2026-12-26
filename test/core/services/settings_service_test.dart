import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/settings_service.dart';

List<String> _capturedLogs = [];
void _installLogCapture() {
  _capturedLogs.clear();
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _capturedLogs.add(message);
  };
}

void _uninstallLogCapture() {
  debugPrint = debugPrintThrottled;
}

void main() {
  setUpAll(() {
    Hive.init(Directory.systemTemp.createTempSync('settings_test_').path);
  });

  group('SettingsService', () {
    test('getDailyCapMinutes returns 0 when Hive is not open', () {
      // Hive is not initialized in unit tests, so it gracefully returns default
      expect(SettingsService.getDailyCapMinutes(), 0);
    });

    test('getMentorCheckinFrequency returns 1 when Hive is not open', () {
      expect(SettingsService.getMentorCheckinFrequency(), 1);
    });

    test('mentor check-in accessors degrade gracefully when Hive is not open',
        () async {
      expect(SettingsService.getMentorLastCheckin(), isNull);
      expect(await SettingsService.setMentorLastCheckin(DateTime(2026, 6, 1)),
          isFalse);
      expect(await SettingsService.setMentorCheckinFrequency(7), isFalse);
    });

    test('getScheduleDurationMinutes returns default when Hive is not open', () {
      final result = SettingsService.getScheduleDurationMinutes();
      expect(result, greaterThan(0));
      // defaultSessionDurationMinutes is 30
      expect(result, 30);
    });

    test('getTeachingDurationMinutes returns default when Hive is not open', () {
      expect(SettingsService.getTeachingDurationMinutes(), 30);
    });

    group('session duration (#1287)', () {
      test('schedule and teaching durations read the persisted Session Duration', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {'sessionDurationMinutes': 45});
        expect(SettingsService.getScheduleDurationMinutes(), 45);
        expect(SettingsService.getTeachingDurationMinutes(), 45);
        await box.deleteFromDisk();
      });

      test('legacy top-level sessionDurationMinutes is honoured before migration', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', <String, dynamic>{});
        await box.put('sessionDurationMinutes', 40);
        expect(SettingsService.getScheduleDurationMinutes(), 40);
        expect(SettingsService.getTeachingDurationMinutes(), 40);
        await box.deleteFromDisk();
      });

      test('dead defaultScheduleDuration/defaultTeachingDuration keys are ignored', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('defaultScheduleDuration', 45);
        await box.put('defaultTeachingDuration', 60);
        // No Session Duration setting stored: both fall back to the
        // SettingsBox default instead of the retired keys.
        expect(SettingsService.getScheduleDurationMinutes(), 30);
        expect(SettingsService.getTeachingDurationMinutes(), 30);
        await box.deleteFromDisk();
      });

      test('unreadable stored value defaults and logs', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {'sessionDurationMinutes': 'not-an-int'});
        expect(SettingsService.getScheduleDurationMinutes(), 30);
        expect(SettingsService.getTeachingDurationMinutes(), 30);
        expect(
          _capturedLogs.any((l) => l.contains('[W]') && l.contains('sessionDurationMinutes')),
          isTrue,
        );
        await box.deleteFromDisk();
      });

      test('out-of-range stored value defaults and logs', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {'sessionDurationMinutes': 500});
        expect(SettingsService.getScheduleDurationMinutes(), 30);
        expect(SettingsService.getTeachingDurationMinutes(), 30);
        expect(
          _capturedLogs.any((l) => l.contains('[W]') && l.contains('out of range')),
          isTrue,
        );
        await box.deleteFromDisk();
      });
    });

    group('wellbeing reminders', () {
      test('returns empty list when Hive is not open', () {
        expect(SettingsService.getWellbeingReminders(), isEmpty);
      });

      test('saveWellbeingReminder returns false when Hive is not open', () async {
        final result = await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '22:00',
          'enabled': true,
        });
        expect(result, isFalse);
      });

      test('saves and retrieves a wellbeing reminder', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('wellbeing_reminders');

        final saved = await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '22:00',
          'enabled': true,
        });
        expect(saved, isTrue);

        final reminders = SettingsService.getWellbeingReminders();
        expect(reminders, hasLength(1));
        expect(reminders.first['reminderType'], 'bedtime');
        expect(reminders.first['time'], '22:00');
        expect(reminders.first['enabled'], isTrue);

        await box.deleteFromDisk();
      });

      test('replaces an existing reminder of the same type', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('wellbeing_reminders');

        await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '22:00',
          'enabled': true,
        });
        await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '23:00',
          'enabled': true,
        });

        final reminders = SettingsService.getWellbeingReminders();
        expect(reminders, hasLength(1));
        expect(reminders.first['time'], '23:00');
        expect(reminders.first['enabled'], isTrue);

        await box.deleteFromDisk();
      });

      test('disabling with an empty time keeps the stored time (#2022)',
          () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('wellbeing_reminders');

        await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '22:00',
          'enabled': true,
          'note': 'wind down',
        });
        await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '',
          'enabled': false,
        });

        final reminders = SettingsService.getWellbeingReminders();
        expect(reminders, hasLength(1));
        expect(reminders.first['time'], '22:00',
            reason: 'a disable must not destroy the stored time');
        expect(reminders.first['enabled'], isFalse);
        expect(reminders.first['note'], 'wind down',
            reason: 'a disable without a note must keep the stored note');

        // Re-enabling (with the LLM emitting no usable time) can still
        // restore the original schedule.
        await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '22:00',
          'enabled': true,
        });
        final restored = SettingsService.getWellbeingReminders().first;
        expect(restored['time'], '22:00');
        expect(restored['enabled'], isTrue);

        await box.deleteFromDisk();
      });

      test('disabling with a garbage time keeps the stored time (#2022)',
          () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('wellbeing_reminders');

        await SettingsService.saveWellbeingReminder({
          'reminderType': 'break',
          'time': '15:30',
          'enabled': true,
        });
        await SettingsService.saveWellbeingReminder({
          'reminderType': 'break',
          'time': 'off',
          'enabled': false,
        });

        final reminders = SettingsService.getWellbeingReminders();
        expect(reminders, hasLength(1));
        expect(reminders.first['time'], '15:30');
        expect(reminders.first['enabled'], isFalse);

        await box.deleteFromDisk();
      });

      test('one malformed entry does not discard valid reminders on read (#770)', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('wellbeing_reminders', [
          {'reminderType': 'bedtime', 'time': '22:00', 'enabled': true},
          'not-a-map',
          {42: 'non-string-key'},
          123,
          {'reminderType': 'break', 'time': '15:30', 'enabled': true},
        ]);

        final reminders = SettingsService.getWellbeingReminders();

        expect(reminders, hasLength(2));
        final types = reminders.map((r) => r['reminderType']).toSet();
        expect(types, containsAll(['bedtime', 'break']));
        // Each skipped entry is logged with its index/value for investigation.
        expect(
          _capturedLogs.any((l) => l.contains('[W]') && l.contains('skipping malformed reminder at index 1')),
          isTrue,
        );
        expect(
          _capturedLogs.any((l) => l.contains('[W]') && l.contains('non-String key')),
          isTrue,
        );
        expect(
          _capturedLogs.any((l) => l.contains('[W]') && l.contains('skipping malformed reminder at index 3')),
          isTrue,
        );

        await box.deleteFromDisk();
      });

      test('next save after a malformed entry preserves valid reminders (#770)', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('wellbeing_reminders', [
          {'reminderType': 'bedtime', 'time': '22:00', 'enabled': true},
          'bogus-entry',
          {'reminderType': 'break', 'time': '15:30', 'enabled': true},
        ]);

        final saved = await SettingsService.saveWellbeingReminder({
          'reminderType': 'pacing',
          'time': '00:30',
          'enabled': true,
        });
        expect(saved, isTrue);

        final reminders = SettingsService.getWellbeingReminders();
        expect(reminders, hasLength(3));
        final byType = {for (final r in reminders) r['reminderType']: r};
        expect(byType.keys, containsAll(['bedtime', 'break', 'pacing']));
        expect(byType['bedtime']!['time'], '22:00');
        expect(byType['break']!['time'], '15:30');

        await box.deleteFromDisk();
      });

      test('stores multiple reminders of different types', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('wellbeing_reminders');

        await SettingsService.saveWellbeingReminder({
          'reminderType': 'bedtime',
          'time': '22:00',
          'enabled': true,
        });
        await SettingsService.saveWellbeingReminder({
          'reminderType': 'break',
          'time': '15:30',
          'enabled': true,
        });
        await SettingsService.saveWellbeingReminder({
          'reminderType': 'pacing',
          'time': '00:30',
          'enabled': true,
        });

        final reminders = SettingsService.getWellbeingReminders();
        expect(reminders, hasLength(3));
        final types = reminders.map((r) => r['reminderType']).toSet();
        expect(types, containsAll(['bedtime', 'break', 'pacing']));

        await box.deleteFromDisk();
      });
    });

    group('lesson reminder gate (#314)', () {
      test('reads the persisted settings record', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {
          'studyRemindersEnabled': true,
          'lessonNotificationsEnabled': false,
        });
        expect(SettingsService.getLessonRemindersEnabled(), isFalse);

        await box.put('settings', {
          'studyRemindersEnabled': false,
          'lessonNotificationsEnabled': true,
        });
        expect(SettingsService.getLessonRemindersEnabled(), isFalse,
            reason: 'the master switch also gates the lesson channel');

        await box.put('settings', {
          'studyRemindersEnabled': true,
          'lessonNotificationsEnabled': true,
        });
        expect(SettingsService.getLessonRemindersEnabled(), isTrue);
        await box.deleteFromDisk();
      });

      test('legacy top-level keys are honoured before migration', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', <String, dynamic>{});
        await box.put('lessonNotificationsEnabled', false);
        expect(SettingsService.getLessonRemindersEnabled(), isFalse);
        await box.deleteFromDisk();
      });

      test('unreadable values default to enabled', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {'lessonNotificationsEnabled': 'nope'});
        expect(SettingsService.getLessonRemindersEnabled(), isTrue);
        await box.deleteFromDisk();
      });
    });

    group('dailyCapMinutes parsing (#1758)', () {
      test('double 60.0 parses to 60 instead of disabling the cap', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('dailyCapMinutes', 60.0);
        expect(SettingsService.getDailyCapMinutes(), 60);
        await box.deleteFromDisk();
      });

      test("unreadable 'abc' falls back to conservative cap and logs", () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('dailyCapMinutes', 'abc');
        final cap = SettingsService.getDailyCapMinutes();
        expect(cap, SettingsService.conservativeDailyCapMinutes);
        expect(cap, greaterThan(0), reason: 'must not read as no-limit');
        expect(
          _capturedLogs.any((l) => l.contains('[W]') && l.contains('getDailyCapMinutes') && l.contains('unreadable dailyCapMinutes')),
          isTrue,
        );
        await box.deleteFromDisk();
      });

      test("numeric string '90' parses to 90", () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('dailyCapMinutes', '90');
        expect(SettingsService.getDailyCapMinutes(), 90);
        await box.deleteFromDisk();
      });

      test('absent key still means no limit (0)', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('dailyCapMinutes');
        expect(SettingsService.getDailyCapMinutes(), 0);
        await box.deleteFromDisk();
      });
    });

    group('mentor check-in persistence (#317)', () {
      test('frequency setter round-trips through the settings box', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);

        expect(await SettingsService.setMentorCheckinFrequency(7), isTrue);
        expect(SettingsService.getMentorCheckinFrequency(), 7);

        await box.deleteFromDisk();
      });

      test('last check-in setter round-trips an ISO timestamp', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        final at = DateTime(2026, 6, 1, 9, 30);

        expect(await SettingsService.setMentorLastCheckin(at), isTrue);
        expect(SettingsService.getMentorLastCheckin(), at);

        await box.deleteFromDisk();
      });

      test('unparsable last check-in reads as null and logs', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put(SettingsService.mentorLastCheckinKey, 'not-a-date');

        expect(SettingsService.getMentorLastCheckin(), isNull);
        expect(
          _capturedLogs
              .any((l) => l.contains('[W]') && l.contains('mentor_last_checkin')),
          isTrue,
        );

        await box.deleteFromDisk();
      });
    });

    group('syllabus focus (#4054)', () {
      test('persists, reads back and clears the focus record', () async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete(SettingsService.syllabusFocusKey);
        final record = <String, dynamic>{
          'subjectId': 'math-hl',
          'subjectTitle': 'Math AA HL',
          'days': 14,
          'expiresAt': DateTime(2026, 9, 15).toIso8601String(),
        };

        expect(SettingsService.getSyllabusFocus(), isNull);
        expect(await SettingsService.setSyllabusFocus(record), isTrue);
        expect(SettingsService.getSyllabusFocus(), record);
        expect(await SettingsService.clearSyllabusFocus(), isTrue);
        expect(SettingsService.getSyllabusFocus(), isNull);

        await box.deleteFromDisk();
      });

      test('a malformed stored focus reads as null and logs', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put(SettingsService.syllabusFocusKey, 'not-a-map');

        expect(SettingsService.getSyllabusFocus(), isNull);
        expect(
          _capturedLogs.any(
            (l) => l.contains('[W]') && l.contains('getSyllabusFocus'),
          ),
          isTrue,
        );

        await box.deleteFromDisk();
      });
    });

    group('failure logging and graceful defaults', () {
      test('logs and defaults when stored values fail to cast', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final cases = <(String, int Function(), int, String)>[
          // #1758: unreadable cap falls back to conservative non-zero cap.
          ('dailyCapMinutes', SettingsService.getDailyCapMinutes, SettingsService.conservativeDailyCapMinutes, 'getDailyCapMinutes'),
          ('mentorCheckinFrequencyDays', SettingsService.getMentorCheckinFrequency, 1, 'getMentorCheckinFrequency'),
        ];

        for (final (key, getter, expected, logSubstring) in cases) {
          _capturedLogs.clear();
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put(key, 'not-an-int');

          expect(getter(), expected, reason: 'expected default for $key');

          expect(
            _capturedLogs.any((l) => l.contains('[W]') && l.contains(logSubstring)),
            isTrue,
            reason: 'expected warning log containing $logSubstring',
          );

          await box.deleteFromDisk();
        }
      });
    });
  });
}
