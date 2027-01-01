import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'settings_screen_test_helpers.dart';

class _NoopAttemptRepository extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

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


/// Scheduler stub whose daily-check run is held open by [gate], so a test
/// can observe the "Check nudges now" tile while a run is in flight (#2363).
class _SlowEngagementScheduler extends EngagementScheduler {
  _SlowEngagementScheduler()
      : super(
          tracker: StudyProgressTracker(
            attemptRepo: _NoopAttemptRepository(),
            l10n: lookupAppLocalizations(const Locale('en')),
          ),
          masteryService: MasteryGraphService(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  final Completer<void> gate = Completer<void>();
  int dailyCheckRuns = 0;

  @override
  Future<Result<void>> runDailyChecksNow() async {
    dailyCheckRuns++;
    await gate.future;
    return Result.success(null);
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

  testWidgets(
    'Check nudges now cannot start a second run while one is in flight (#2363)',
    (tester) async {
      final scheduler = _SlowEngagementScheduler();
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(),
        engagementScheduler: scheduler,
      );

      final tileTitle = find.text('Check Nudges Now');
      await scrollToWidget(tester, tileTitle);
      await tester.pump();
      final tileFinder = find.ancestor(
        of: tileTitle,
        matching: find.byType(ListTile),
      );

      await tester.tap(tileTitle);
      await tester.pump();

      expect(scheduler.dailyCheckRuns, 1);
      expect(tester.widget<ListTile>(tileFinder).enabled, isFalse);
      expect(tester.widget<ListTile>(tileFinder).onTap, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // A second tap while the run is in flight must not start another run.
      await tester.tap(tileTitle);
      await tester.pump();
      expect(scheduler.dailyCheckRuns, 1);

      scheduler.gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Nudge check complete'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.widget<ListTile>(tileFinder).enabled, isTrue);

      // The tile is usable again once the run finished.
      await tester.tap(tileTitle);
      await tester.pump();
      expect(scheduler.dailyCheckRuns, 2);
      await tester.pumpAndSettle();
    },
  );
}
