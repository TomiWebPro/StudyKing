import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/notification_service.dart';

import 'settings_screen_test_helpers.dart';

/// Hand-written fake for the OS-notification side of sign-out-with-clear
/// (#1837): scheduled reminders live in the OS, not in Hive.
class _FakeNotificationService extends NotificationService {
  bool cancelAllCalled = false;
  bool shouldFail = false;

  @override
  Future<Result<void>> cancelAll() async {
    cancelAllCalled = true;
    if (shouldFail) return Result.failure('Simulated cancel all error');
    return Result.success(null);
  }
}

void main() {
  testWidgets(
    'sign out with clear data cancels scheduled notifications (#1837)',
    (tester) async {
      final notificationService = _FakeNotificationService();
      final backupService = FakeDataBackupService();
      final secureApiKeyService = FakeSecureApiKeyService();

      await pumpWithSettings(
        tester,
        notificationService: notificationService,
        backupService: backupService,
        secureApiKeyService: secureApiKeyService,
      );

      final signOutTile = find.text('Sign Out');
      await scrollToWidget(tester, signOutTile);
      await tester.tap(signOutTile);
      await tester.pumpAndSettle();

      // Ask for the destructive "clear all data" variant.
      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();

      expect(
        notificationService.cancelAllCalled,
        isTrue,
        reason: 'armed reminders must not survive a clear-data sign out',
      );
      expect(backupService.clearStudyDataCalled, isTrue);
      expect(secureApiKeyService.clearAllCalled, isTrue);
    },
  );

  testWidgets(
    'a cancelAll failure on sign out is surfaced, not reported as success (#1837)',
    (tester) async {
      final notificationService = _FakeNotificationService()..shouldFail = true;
      final backupService = FakeDataBackupService();

      await pumpWithSettings(
        tester,
        notificationService: notificationService,
        backupService: backupService,
        secureApiKeyService: FakeSecureApiKeyService(),
      );

      final signOutTile = find.text('Sign Out');
      await scrollToWidget(tester, signOutTile);
      await tester.tap(signOutTile);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Sign out – Done'), findsNothing);
      expect(
        backupService.clearStudyDataCalled,
        isFalse,
        reason:
            'the purge is aborted when the notifications cannot be cancelled',
      );
    },
  );
}
