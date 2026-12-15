import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/mastery_progress_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

Widget _buildTestApp(Widget child, {TestNavigatorObserver? navigatorObserver}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
    home: Scaffold(body: child),
  );
}

void main() {
  group('MasteryProgressCard', () {
    testWidgets('renders with null snapshot gracefully', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const MasteryProgressCard(),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0'), findsAtLeast(1));
      expect(find.text('0%'), findsAtLeast(1));
    });

    testWidgets('renders with empty snapshot', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const MasteryProgressCard(snapshot: MasterySnapshot()),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0'), findsAtLeast(1));
    });

    testWidgets('displays correct topic counts', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 10,
          masteredTopics: 4,
          weakTopics: 2,
          averageAccuracy: 0.75,
          avgReadiness: 0.6,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.text('10'), findsOneWidget);
      expect(find.text('4'), findsAtLeast(1));
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('displays mastery overview header', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const MasteryProgressCard(snapshot: MasterySnapshot()),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.analytics), findsOneWidget);
    });

    testWidgets('shows linear progress indicator', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 2,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('shows 0 mastery when no topics', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 0,
          masteredTopics: 0,
          weakTopics: 0,
        )),
      ));
      await tester.pumpAndSettle();

      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, 0.0);
    });

    testWidgets('shows 100% mastery when all topics mastered', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 5,
          weakTopics: 0,
        )),
      ));
      await tester.pumpAndSettle();

      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, 1.0);
    });

    testWidgets('shows correct inProgress count', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 10,
          masteredTopics: 4,
          weakTopics: 2,
        )),
      ));
      await tester.pumpAndSettle();

      // inProgress = 10 - 4 - 2 = 4
      expect(find.text('4'), findsAtLeast(1));
      expect(find.text('10'), findsOneWidget);
    });

    testWidgets('shows zero inProgress when all mastered', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 5,
          weakTopics: 0,
        )),
      ));
      await tester.pumpAndSettle();

      // inProgress = 5 - 5 - 0 = 0
      // 0 appears many times (for inProgress, weakTopics, avgAccuracy)
      expect(find.text('0'), findsAtLeast(1));
    });

    testWidgets('shows 40% progress bar for 2/5 mastered', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 2,
          weakTopics: 1,
        )),
      ));
      await tester.pumpAndSettle();

      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, closeTo(0.4, 0.01));
    });

    testWidgets('shows names for all stat columns', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 10,
          masteredTopics: 3,
          weakTopics: 2,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Total Topics'), findsOneWidget);
      expect(find.text('Mastered'), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
    });

    testWidgets('shows stale data banner when daysSinceUpdate >= 3', (tester) async {
      final oldDate = DateTime.now().subtract(const Duration(days: 3));
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 2,
          weakTopics: 1,
          averageAccuracy: 0.6,
          avgReadiness: 0.5,
          lastUpdated: oldDate,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('days ago'), findsWidgets);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
    });

    testWidgets('shows warning banner when daysSinceUpdate >= 7', (tester) async {
      final oldDate = DateTime.now().subtract(const Duration(days: 7));
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 2,
          weakTopics: 1,
          averageAccuracy: 0.6,
          avgReadiness: 0.5,
          lastUpdated: oldDate,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('days ago'), findsWidgets);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('no stale data banner when just updated', (tester) async {
      final recentDate = DateTime.now().subtract(const Duration(days: 1));
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 2,
          weakTopics: 1,
          averageAccuracy: 0.6,
          avgReadiness: 0.5,
          lastUpdated: recentDate,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.info_outline), findsNothing);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    });

    group('DST calendar-day arithmetic', () {
      testWidgets('stale badge counts calendar days, not elapsed 24h '
          'periods, across a spring-forward-like 49h span', (tester) async {
        // Fri 2026-03-27 23:00 -> Mon 2026-03-30 01:00 spans a
        // spring-forward (a 23h calendar day): 49 elapsed hours
        // but 3 calendar days. Elapsed-time inDays truncates to 2,
        // so the >= 3 staleness badge would be suppressed for a
        // full day and the user-facing count would read "2 days ago".
        await tester.pumpWidget(_buildTestApp(
          MasteryProgressCard(
            asOf: DateTime(2026, 3, 30, 1),
            snapshot: MasterySnapshot(
              totalTopics: 5,
              masteredTopics: 2,
              weakTopics: 1,
              averageAccuracy: 0.6,
              avgReadiness: 0.5,
              lastUpdated: DateTime(2026, 3, 27, 23),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('3 days ago'), findsOneWidget);
        expect(find.byIcon(Icons.info_outline), findsOneWidget);
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      });

      testWidgets('stale badge counts calendar days across a '
          'fall-back-like 51h span', (tester) async {
        // Fri 2026-10-23 23:00 -> Mon 2026-10-26 01:00 spans a
        // fall-back (a 25h calendar day): 51 elapsed hours but
        // 3 calendar days. Elapsed-time inDays truncates to 2 and
        // the >= 3 staleness badge would be suppressed.
        await tester.pumpWidget(_buildTestApp(
          MasteryProgressCard(
            asOf: DateTime(2026, 10, 26, 1),
            snapshot: MasterySnapshot(
              totalTopics: 5,
              masteredTopics: 2,
              weakTopics: 1,
              averageAccuracy: 0.6,
              avgReadiness: 0.5,
              lastUpdated: DateTime(2026, 10, 23, 23),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('3 days ago'), findsOneWidget);
        expect(find.byIcon(Icons.info_outline), findsOneWidget);
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      });

      testWidgets('warning severity counts calendar days, not elapsed '
          '24h periods, across a spring-forward-like 167h span', (tester) async {
        // Mon 2026-03-23 23:00 -> Mon 2026-03-30 23:00 spans a
        // spring-forward: 167 elapsed hours but 7 calendar days.
        // Elapsed-time inDays truncates to 6, so the badge would
        // stay at info severity instead of escalating to the
        // warning for a full day.
        await tester.pumpWidget(_buildTestApp(
          MasteryProgressCard(
            asOf: DateTime(2026, 3, 30, 23),
            snapshot: MasterySnapshot(
              totalTopics: 5,
              masteredTopics: 2,
              weakTopics: 1,
              averageAccuracy: 0.6,
              avgReadiness: 0.5,
              lastUpdated: DateTime(2026, 3, 23, 23),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('7 days ago'), findsOneWidget);
        expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
        expect(find.byIcon(Icons.info_outline), findsNothing);
      });
    });

    testWidgets('shows weak topics stat label', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 10,
          masteredTopics: 4,
          weakTopics: 3,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Weak Areas'), findsOneWidget);
    });

    testWidgets('handles zero totalTopics gracefully', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 0,
          masteredTopics: 0,
          weakTopics: 0,
        )),
      ));
      await tester.pumpAndSettle();

      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, 0.0);
    });

    testWidgets('shows accuracy stat column', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 10,
          masteredTopics: 4,
          weakTopics: 2,
          averageAccuracy: 0.85,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Accuracy'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
    });

    testWidgets('shows readiness stat column', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 10,
          masteredTopics: 4,
          weakTopics: 2,
          avgReadiness: 0.7,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Readiness'), findsOneWidget);
      expect(find.text('70%'), findsOneWidget);
    });

    testWidgets('syllabus accuracy is pooled attempt rate, not topic mean',
        (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(
          syllabusMastery: [
            MasteryState(
              studentId: 's1',
              topicId: 't1',
              accuracy: 0.9,
              totalAttempts: 100,
              correctAttempts: 90,
              lastAttempt: now,
              lastUpdated: now,
            ),
            MasteryState(
              studentId: 's1',
              topicId: 't2',
              accuracy: 0.0,
              totalAttempts: 1,
              correctAttempts: 0,
              lastAttempt: now,
              lastUpdated: now,
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      // Pooled 90/101 rounds to 89%; the old per-topic mean would show 45%.
      expect(find.text('89%'), findsOneWidget);
      expect(find.text('45%'), findsNothing);
    });

    testWidgets('handles null lastUpdated', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 2,
          weakTopics: 1,
        )),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
    });
  });
}
