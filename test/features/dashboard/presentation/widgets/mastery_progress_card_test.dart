import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/mastery_progress_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

MasteryState _masteryState(
  String topicId, {
  MasteryLevel level = MasteryLevel.novice,
  double accuracy = 0.0,
  int attempts = 1,
}) {
  final when = DateTime(2026, 12, 18);
  return MasteryState(
    studentId: 'student-1',
    topicId: topicId,
    masteryLevel: level,
    accuracy: accuracy,
    readinessScore: accuracy,
    totalAttempts: attempts,
    lastAttempt: when,
    lastUpdated: when,
  );
}

/// Value of the stat tile labelled [label] (the three KPI tiles render a
/// Column with the value Text above the label Text).
String _statValue(WidgetTester tester, String label) {
  final column = tester.widget<Column>(
    find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  );
  return (column.children.first as Text).data!;
}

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

    testWidgets('does not count unattempted syllabus topics as in progress',
        (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(
          syllabusMastery: [
            MasteryState(
              studentId: 's',
              topicId: 't1',
              // Proficient yet inaccurate, as restored rows can be.
              masteryLevel: MasteryLevel.proficient,
              accuracy: 0.2,
              lastAttempt: now,
              lastUpdated: now,
            ),
          ],
          syllabusTotalTopics: 1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('-1'), findsNothing);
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

    group('syllabus denominator', () {
      MasteryState syllabusState({
        required String topicId,
        MasteryLevel level = MasteryLevel.novice,
        double accuracy = 0.5,
      }) {
        final now = DateTime.now();
        return MasteryState(
          studentId: 's1',
          topicId: topicId,
          accuracy: accuracy,
          masteryLevel: level,
          lastAttempt: now,
          lastUpdated: now,
        );
      }

      testWidgets(
          'a 10-topic syllabus with 1 proficient tracked topic shows 10%, not 100%',
          (tester) async {
        await tester.pumpWidget(_buildTestApp(
          MasteryProgressCard(
            syllabusMastery: [
              syllabusState(
                topicId: 't1',
                level: MasteryLevel.proficient,
                accuracy: 0.9,
              ),
            ],
            syllabusTotalTopics: 10,
          ),
        ));
        await tester.pumpAndSettle();

        final progress = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(progress.value, closeTo(0.1, 0.001));
        // Total topics comes from the syllabus, not from the tracked states.
        expect(find.text('10'), findsOneWidget);
        expect(find.text('9'), findsOneWidget); // in progress = 10 - 1 - 0
      });

      testWidgets(
          'no mastery records with a known topic count is 0%, not no-data',
          (tester) async {
        await tester.pumpWidget(_buildTestApp(
          const MasteryProgressCard(
            syllabusMastery: [],
            syllabusTotalTopics: 10,
          ),
        ));
        await tester.pumpAndSettle();

        expect(
          find.text('No mastery data for this syllabus yet.'),
          findsNothing,
        );
        final progress = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(progress.value, 0.0);
      });
    });
  });

  group('MasteryProgressCard in-progress arithmetic (#3991)', () {
    testWidgets(
        '10-topic syllabus with 1 mastered topic does not claim 9 are in '
        'progress', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(
          syllabusMastery: [
            _masteryState('t1', level: MasteryLevel.proficient, accuracy: 0.9),
          ],
          syllabusTotalTopics: 10,
          subjectTitle: 'Biology',
        ),
      ));
      await tester.pumpAndSettle();

      expect(_statValue(tester, 'Remaining'), '9');
      expect(find.text('In Progress'), findsNothing);
    });

    testWidgets('proficient state with accuracy < 0.6 never renders negative',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(
          syllabusMastery: [
            _masteryState(
              't1',
              level: MasteryLevel.proficient,
              accuracy: 0.5,
            ),
          ],
          syllabusTotalTopics: 10,
          subjectTitle: 'Biology',
        ),
      ));
      await tester.pumpAndSettle();

      // Mastery wins over weak: the overlapping topic is counted once, so the
      // nine unattempted topics stay remaining instead of double-subtracted.
      expect(_statValue(tester, 'Mastered'), '1');
      expect(_statValue(tester, 'Remaining'), '9');
      expect(find.textContaining('-'), findsNothing);
    });

    testWidgets('snapshot path clamps a negative in-progress estimate',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        MasteryProgressCard(snapshot: MasterySnapshot(
          totalTopics: 5,
          masteredTopics: 4,
          weakTopics: 3,
        )),
      ));
      await tester.pumpAndSettle();

      expect(_statValue(tester, 'In Progress'), '0');
    });
  });
}
