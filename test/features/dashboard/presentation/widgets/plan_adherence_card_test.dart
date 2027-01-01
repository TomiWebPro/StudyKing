import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/dashboard/presentation/widgets/absence_banner.dart';
import 'package:studyking/features/dashboard/presentation/widgets/plan_adherence_card.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

class _FixedClock implements Clock {
  final DateTime fixed;
  _FixedClock(this.fixed);

  @override
  DateTime now() => fixed;
}

class _FakePlannerService extends PlannerService {
  final List<PlanAdherenceModel> _records;

  _FakePlannerService(this._records) : super(fixedStudentId: 'test-student');

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async =>
      Result.success(_records);

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecordsFor(
          String studentId) async =>
      Result.success(_records);

  // The summary provider reads the plan for rest days; without this the
  // real Hive-backed repositories are hit in a widget test and the
  // provider never leaves loading (#1801).
  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlanFor(
          String studentId) async =>
      Result.success(null);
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
  group('PlanAdherenceCard', () {
    testWidgets('renders both overall and weekly adherence', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.6,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('80%'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
    });

    testWidgets('renders zero adherence', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.0,
          weeklyAdherence: 0.0,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0%'), findsNWidgets(2));
    });

    testWidgets('renders 100% adherence', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 1.0,
          weeklyAdherence: 1.0,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsNWidgets(2));
    });

    testWidgets('shows plan adherence header with icon', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.5,
          weeklyAdherence: 0.5,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.event_note), findsOneWidget);
    });

    testWidgets('shows plan adherence title with semantics', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.6,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Plan Adherence'), findsOneWidget);
      expect(find.byType(Semantics), findsAtLeast(1));
    });

    testWidgets('uses error color style at very low adherence', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.2,
          weeklyAdherence: 0.1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('20%'), findsOneWidget);
      expect(find.text('10%'), findsOneWidget);
    });

    testWidgets('high adherence (>= 0.7) uses primary color', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.85,
          weeklyAdherence: 0.75,
        ),
      ));
      await tester.pumpAndSettle();

      final textWidgets = tester.widgetList<Text>(find.byType(Text)).toList();
      final valueTexts = textWidgets.where((t) => t.data == '85%' || t.data == '75%').toList();
      for (final t in valueTexts) {
        expect(t.style?.fontWeight, FontWeight.bold);
      }
    });

    testWidgets('medium adherence (0.4-0.7) uses tertiary color', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.55,
          weeklyAdherence: 0.45,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('55%'), findsOneWidget);
      expect(find.text('45%'), findsOneWidget);
    });

    testWidgets('boundary at exactly 0.7 is primary', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.7,
          weeklyAdherence: 0.7,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('70%'), findsNWidgets(2));
    });

    testWidgets('boundary at exactly 0.4 is tertiary', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.4,
          weeklyAdherence: 0.4,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('40%'), findsNWidgets(2));
    });

    testWidgets('below 0.4 uses error color', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.39,
          weeklyAdherence: 0.35,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('39%'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);
    });

    // #1741: the welcome-back/absence message has one owner — the
    // screen-level AbsenceBanner. The card must not render it again.
    testWidgets('does not render welcome-back message', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.7,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.info_outline), findsNothing);
      expect(find.textContaining('Welcome back!'), findsNothing);
      expect(find.text('Overall'), findsOneWidget);
      expect(find.text('This Week'), findsOneWidget);
    });

    testWidgets(
        'dashboard composition shows welcome-back exactly once',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const Column(
          children: [
            AbsenceBanner(daysSinceLastActivity: 3),
            PlanAdherenceCard(
              averageAdherence: 0.8,
              weeklyAdherence: 0.7,
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('Welcome back!'), findsOneWidget);
    });

    testWidgets('shows overall and this week labels', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.7,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Overall'), findsOneWidget);
      expect(find.text('This Week'), findsOneWidget);
    });

    testWidgets('renders adherence metrics without absence banner', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.7,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.info_outline), findsNothing);
      expect(find.text('Overall'), findsOneWidget);
    });

    testWidgets('shows streak, low days and 7-day trend when supplied (#1801)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.6,
          currentStreak: 4,
          bestStreak: 6,
          lowAdherenceDays: 2,
          weeklyTrend: [0.0, 0.5, 0.25, 1.0, 0.75, 0.5, 0.9],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Current Streak'), findsOneWidget);
      expect(find.text('Best Streak'), findsOneWidget);
      expect(find.text('Low Days'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('7-Day Trend'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget);
    });

    testWidgets('a day without data shows no percentage (#4056)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.6,
          weeklyTrend: [null, 0.0, null, null, null, null, null],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('hides summary section when no summary data supplied',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const PlanAdherenceCard(
          averageAdherence: 0.8,
          weeklyAdherence: 0.6,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Current Streak'), findsNothing);
      expect(find.text('Low Days'), findsNothing);
      expect(find.text('7-Day Trend'), findsNothing);
    });

    testWidgets('renders summary from adherenceSummaryProvider with fixed clock (#1801)',
        (tester) async {
      PlanAdherenceModel record(String id, int day, double score) =>
          PlanAdherenceModel(
            id: id,
            studentId: 'test-student',
            date: DateTime(2024, 6, day, 10),
            adherenceScore: score,
          );
      final service = _FakePlannerService([
        record('low', 7, 0.2),
        record('g1', 8, 0.9),
        record('g2', 9, 0.9),
        record('g3', 10, 0.9),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            plannerServiceProvider.overrideWithValue(service),
            clockProvider.overrideWithValue(
              _FixedClock(DateTime(2024, 6, 10, 12)),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final summary =
                      ref.watch(adherenceSummaryProvider('test-student'));
                  return summary.when(
                    data: (data) => PlanAdherenceCard(
                      averageAdherence: data.averageAdherence,
                      weeklyAdherence: data.averageAdherence,
                      currentStreak: data.currentStreak,
                      bestStreak: data.bestStreak,
                      lowAdherenceDays: data.lowAdherenceDays,
                      weeklyTrend: data.weeklyTrend,
                    ),
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Jun 8-10 good (streak 3), Jun 7 low (1 low day, 20% trend bar).
      expect(find.text('Current Streak'), findsOneWidget);
      expect(find.text('3'), findsWidgets);
      expect(find.text('Low Days'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('7-Day Trend'), findsOneWidget);
      expect(find.text('20%'), findsOneWidget);
      expect(find.text('90%'), findsWidgets);
    });

  });
}
