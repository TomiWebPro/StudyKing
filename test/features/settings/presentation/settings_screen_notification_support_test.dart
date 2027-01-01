import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

/// Service reporting a denied Android notification permission, as the real
/// service does after init observed a denial.
class _DeniedPermissionNotificationService extends NotificationService {
  @override
  bool? get notificationsPermissionGranted => false;
}

void main() {
  Finder masterSwitch() => find.descendant(
        of: find.widgetWithText(SwitchListTile, 'Enable Notifications'),
        matching: find.byType(Switch),
      );

  group('SettingsScreen - notification capability notices', () {
    testWidgets(
      'unsupported platform: explains it, disables the switch and hides '
      'the reminder toggles',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(studyRemindersEnabled: true),
          notificationService: NotificationService(
            platformSupport: NotificationPlatformSupport.unsupported,
          ),
        );

        final notice = find.text(
          'System notifications are not supported on this platform.',
        );
        await scrollToWidget(tester, notice);
        expect(notice, findsOneWidget);

        // A persisted ON setting must not be shown as an armed reminder.
        expect(tester.widget<Switch>(masterSwitch()).value, isFalse);
        expect(tester.widget<Switch>(masterSwitch()).onChanged, isNull);
        expect(find.text('Daily Reminders'), findsNothing);
      },
    );

    testWidgets(
      'Linux: explains that reminders only fire while the app is open',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(studyRemindersEnabled: true),
          notificationService: NotificationService(
            platformSupport: NotificationPlatformSupport.inAppOnly,
          ),
        );

        final notice = find.textContaining(
          "can't be scheduled on this platform",
        );
        await scrollToWidget(tester, notice);
        expect(notice, findsOneWidget);
        // The in-app fallback still delivers reminders while running, so the
        // master switch stays usable.
        expect(tester.widget<Switch>(masterSwitch()).onChanged, isNotNull);
      },
    );

    testWidgets(
      'denied permission: explains it and disables the reminder switch',
      (tester) async {
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(studyRemindersEnabled: true),
          notificationService: _DeniedPermissionNotificationService(),
        );

        final notice = find.textContaining('Notification permission is denied');
        await scrollToWidget(tester, notice);
        expect(notice, findsOneWidget);
        expect(tester.widget<Switch>(masterSwitch()).value, isFalse);
        expect(tester.widget<Switch>(masterSwitch()).onChanged, isNull);
      },
    );
  });
}
