import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'settings_screen_test_helpers.dart';

/// Scheduler stub that returns a scripted [Result] from
/// [runDailyChecksNow] without touching Hive or notifications.
class _StubEngagementScheduler implements EngagementScheduler {
  _StubEngagementScheduler(this.result);

  final Result<void> result;
  int runCount = 0;

  @override
  Future<Result<void>> runDailyChecksNow() async {
    runCount++;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _tapCheckNudgesTile(WidgetTester tester) async {
  final tile = find.widgetWithText(ListTile, 'Check Nudges Now');
  await scrollToWidget(tester, tile);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  group('SettingsScreen - check nudges now', () {
    testWidgets('a failed nudge run shows the failure message, not success',
        (tester) async {
      final scheduler =
          _StubEngagementScheduler(Result.failure('scheduler exploded'));
      await pumpWithSettings(tester, engagementScheduler: scheduler);

      await _tapCheckNudgesTile(tester);

      expect(scheduler.runCount, 1);
      expect(find.text('Nudge check failed'), findsOneWidget);
      expect(find.text('Nudge check complete'), findsNothing);
    });

    testWidgets('a successful nudge run shows the completion message',
        (tester) async {
      final scheduler = _StubEngagementScheduler(Result.success(null));
      await pumpWithSettings(tester, engagementScheduler: scheduler);

      await _tapCheckNudgesTile(tester);

      expect(scheduler.runCount, 1);
      expect(find.text('Nudge check complete'), findsOneWidget);
      expect(find.text('Nudge check failed'), findsNothing);
    });
  });
}
