import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
    fakeScheduler.syncedSettings.clear();
    fakeScheduler.nextUpdateResult = Result.success(null);
  });

  group('SettingsScreen - Daily Reminders', () {
    testWidgets(
      'confirming the reminder time pushes the new time into the '
      'scheduler that owns the OS alarm',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
        );

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();

        // Confirm the picker with its default (9:00) value.
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(fakeScheduler.syncedSettings, isNotEmpty);
        final synced = fakeScheduler.syncedSettings.last;
        expect(synced.dailyReminderEnabled, isTrue);
        expect(synced.dailyReminderHour, 9);
        expect(synced.dailyReminderMinute, 0);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'the daily reminders toggle persists the setting and syncs the alarm',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: false,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
        );

        final toggle = find.text('Daily Reminders');
        await scrollToWidget(tester, toggle);
        await tester.pumpAndSettle();

        // Tap the switch itself (tapping the tile title
        // does not trigger the toggle).
        final switchFinder = find.descendant(
          of: find.widgetWithText(SwitchListTile, 'Daily Reminders'),
          matching: find.byType(Switch),
        );
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(tester.widget<Switch>(switchFinder).value, isTrue);
        // The toggle persisted through the settings repository.
        expect(fakeRepo.settings.dailyReminderEnabled, isTrue);
        // ... and the OS alarm was re-armed from the persisted settings.
        expect(fakeScheduler.syncedSettings, isNotEmpty);
        expect(fakeScheduler.syncedSettings.last.dailyReminderEnabled, isTrue);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a failed alarm arm rolls the toggle back to OFF and shows an error',
      (tester) async {
        fakeScheduler.nextUpdateResult =
            Result.failure('simulated arm failure');
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: false,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
        );

        final toggle = find.text('Daily Reminders');
        await scrollToWidget(tester, toggle);
        await tester.pumpAndSettle();

        final switchFinder = find.descendant(
          of: find.widgetWithText(SwitchListTile, 'Daily Reminders'),
          matching: find.byType(Switch),
        );
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        // The toggle must not stay ON while the OS alarm is unarmed.
        expect(tester.widget<Switch>(switchFinder).value, isFalse);
        expect(fakeRepo.settings.dailyReminderEnabled, isFalse);
        expect(find.text('Something went wrong'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  });
}
