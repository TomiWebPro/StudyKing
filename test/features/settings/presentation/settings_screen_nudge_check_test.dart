import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'settings_screen_test_helpers.dart';

/// Scheduler stub whose daily-check outcome the test controls. The real
/// scheduler reports failures through its Result, never by throwing, so the
/// failure snackbar must be driven by the returned Result (#1222).
class _StubNudgeScheduler extends EngagementScheduler {
  _StubNudgeScheduler(this.result)
      : super(
          tracker: StudyProgressTracker(
            attemptRepo: AttemptRepository(),
            l10n: lookupAppLocalizations(const Locale('en')),
          ),
          masteryService: MasteryGraphService(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  final Result<void> result;
  int calls = 0;

  @override
  Future<Result<void>> runDailyChecksNow() async {
    calls++;
    return result;
  }
}

void main() {
  testWidgets('a failed nudge check shows the failure snackbar, not success',
      (tester) async {
    final scheduler = _StubNudgeScheduler(Result.failure('boom'));
    await pumpWithSettings(tester, engagementScheduler: scheduler);
    await scrollToWidget(tester, find.text('Check Nudges Now'));

    await tester.tap(find.text('Check Nudges Now'));
    await tester.pumpAndSettle();

    expect(scheduler.calls, 1);
    expect(find.text('Nudge check failed'), findsOneWidget);
    expect(find.text('Nudge check complete'), findsNothing);
  });

  testWidgets('a successful nudge check still shows the success snackbar',
      (tester) async {
    final scheduler = _StubNudgeScheduler(Result.success(null));
    await pumpWithSettings(tester, engagementScheduler: scheduler);
    await scrollToWidget(tester, find.text('Check Nudges Now'));

    await tester.tap(find.text('Check Nudges Now'));
    await tester.pumpAndSettle();

    expect(scheduler.calls, 1);
    expect(find.text('Nudge check complete'), findsOneWidget);
    expect(find.text('Nudge check failed'), findsNothing);
  });
}
