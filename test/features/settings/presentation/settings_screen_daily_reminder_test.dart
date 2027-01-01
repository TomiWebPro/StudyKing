import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  final List<MethodCall> notificationCalls = [];

  setUp(() {
    notificationCalls.clear();
    fakeRepo.failUpdateSettings = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (MethodCall methodCall) async {
        if (methodCall.method == 'getLocalTimezone') {
          return 'Europe/Berlin';
        }
        return null;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (MethodCall methodCall) async {
        notificationCalls.add(methodCall);
        switch (methodCall.method) {
          case 'initialize':
            return true;
          default:
            return null;
        }
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      null,
    );
  });

  group('SettingsScreen - Daily Reminders', () {
    testWidgets(
      'a failed reminder-time save shows an error and leaves the alarm unarmed',
      (tester) async {
        final notif = FakeNotificationService();
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          notificationService: notif,
        );
        fakeRepo.failUpdateSettings = true;
        addTearDown(() => fakeRepo.failUpdateSettings = false);

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();

        // Confirm the picker with its default (9:00) value.
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(find.text('Something went wrong'), findsOneWidget);
        expect(notif.dailyReminderTimes, isEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'the alarm is armed from the persisted time via the shared '
      'notification service',
      (tester) async {
        final notif = FakeNotificationService();
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          notificationService: notif,
        );
        // The repository persists 7:15 no matter what was picked: the alarm
        // must follow what was persisted, not the picked 9:00.
        fakeRepo.forcedDailyReminderTime = const TimeOfDay(hour: 7, minute: 15);
        addTearDown(() => fakeRepo.forcedDailyReminderTime = null);

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(notif.dailyReminderTimes, [const TimeOfDay(hour: 7, minute: 15)]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'confirming the reminder time schedules the daily alarm '
      'with the shared notification id',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          realNotificationService: true,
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

        final zonedCalls =
            notificationCalls.where((c) => c.method == 'zonedSchedule').toList();
        expect(zonedCalls, hasLength(1));
        final args = zonedCalls.single.arguments as Map<Object?, Object?>;
        expect(args['id'], NotificationIds.dailyReminder);
        final scheduled = DateTime.parse(args['scheduledDateTime'] as String);
        expect(scheduled.hour, 9);
        expect(scheduled.minute, 0);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a failed settings write shows an error and does not arm the alarm',
      (tester) async {
        fakeRepo.failUpdateSettings = true;
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          realNotificationService: true,
        );

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(SnackBar), findsOneWidget);
        expect(
          notificationCalls.where((c) => c.method == 'zonedSchedule'),
          isEmpty,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a failed notification init is surfaced instead of silently skipping the alarm',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          realNotificationService: true,
        );

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();

        // Make the plugin init fail before confirming the picker.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') {
              throw PlatformException(code: 'init_failed');
            }
            return null;
          },
        );

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(SnackBar), findsOneWidget);
        expect(
          notificationCalls.where((c) => c.method == 'zonedSchedule'),
          isEmpty,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a failed schedule is surfaced to the user',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          realNotificationService: true,
        );

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();

        // Both the zoned schedule and its interval fallback fail.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            if (methodCall.method == 'zonedSchedule' ||
                methodCall.method == 'periodicallyShow') {
              throw PlatformException(code: 'schedule_failed');
            }
            return null;
          },
        );

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(SnackBar), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a reminder disabled while the picker is open is cancelled, not armed',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          realNotificationService: true,
        );

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();

        // The persisted setting flips to disabled while the picker is open.
        fakeRepo.settings =
            SettingsBox(dailyReminderEnabled: false, dailyReminderHour: 9);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        final cancelCalls =
            notificationCalls.where((c) => c.method == 'cancel').toList();
        expect(cancelCalls, hasLength(1));
        expect(
          (cancelCalls.single.arguments as Map<Object?, Object?>)['id'],
          NotificationIds.dailyReminder,
        );
        expect(
          notificationCalls.where((c) => c.method == 'zonedSchedule'),
          isEmpty,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a failed cancel while the reminder is disabled is surfaced',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          realNotificationService: true,
        );

        final reminderTimeTile = find.text('Reminder Time');
        await scrollToWidget(tester, reminderTimeTile);
        await tester.pumpAndSettle();
        await tester.tap(reminderTimeTile);
        await tester.pumpAndSettle();

        // The persisted setting flips to disabled while the picker is
        // open, and cancelling the armed alarm fails.
        fakeRepo.settings =
            SettingsBox(dailyReminderEnabled: false, dailyReminderHour: 9);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            if (methodCall.method == 'cancel') {
              throw PlatformException(code: 'cancel_failed');
            }
            return null;
          },
        );

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(SnackBar), findsOneWidget);
        expect(
          notificationCalls.where((c) => c.method == 'zonedSchedule'),
          isEmpty,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'shows a warning when the OS blocks notifications',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            switch (methodCall.method) {
              case 'initialize':
                return true;
              case 'areNotificationsEnabled':
                return false;
              default:
                return null;
            }
          },
        );

        await pumpWithSettings(tester, initialSettings: SettingsBox());

        final warning = find.text('Notifications are blocked by the system');
        await scrollToWidget(tester, warning);
        await tester.pumpAndSettle();

        expect(warning, findsOneWidget);
        expect(
          find.text(
            'Allow notifications for StudyKing in your device settings to receive reminders',
          ),
          findsOneWidget,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'hides the warning when notifications are allowed',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            switch (methodCall.method) {
              case 'initialize':
                return true;
              case 'areNotificationsEnabled':
                return true;
              default:
                return null;
            }
          },
        );

        await pumpWithSettings(tester, initialSettings: SettingsBox());

        expect(
          find.text('Notifications are blocked by the system'),
          findsNothing,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'the daily reminders toggle persists the setting',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            dailyReminderEnabled: false,
            dailyReminderHour: 9,
            dailyReminderMinute: 0,
          ),
          realNotificationService: true,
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
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  });
}
