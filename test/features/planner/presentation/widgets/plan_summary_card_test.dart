import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/presentation/widgets/plan_summary_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

void main() {
  Widget buildApp(Widget widget,
      {TestNavigatorObserver? navigatorObserver,
      Locale locale = const Locale('en')}) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: Scaffold(body: widget),
    );
  }

  group('PlanSummaryCard', () {
    testWidgets('renders plan summary title and icon', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.75,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.text('Plan Summary'), findsOneWidget);
      expect(find.byIcon(Icons.summarize), findsOneWidget);
    });

    testWidgets('shows total questions and time', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 100,
            totalMinutes: 600,
            newTopics: 10,
            reviewTopics: 5,
            estimatedCoverage: 0.8,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.textContaining('100Q'), findsOneWidget);
      expect(find.textContaining('600 min'), findsOneWidget);
    });

    testWidgets('shows new and review topic counts', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 8,
            reviewTopics: 4,
            estimatedCoverage: 0.6,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.text('8 new · Topics'), findsOneWidget);
      expect(find.text('4 review · Topics'), findsOneWidget);
    });

    testWidgets('localizes the subject count for the es locale',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.85,
            focusAreas: [],
          ),
          syllabusGoals: const [
            SyllabusGoal(subjectId: 'math', subjectTitle: 'Math'),
            SyllabusGoal(subjectId: 'physics', subjectTitle: 'Physics'),
          ],
        ),
        locale: const Locale('es'),
      ));

      expect(find.textContaining('2 materias'), findsOneWidget);
      expect(find.text('5 nuevos · Temas'), findsOneWidget);
      expect(find.text('3 revisión · Temas'), findsOneWidget);
    });

    testWidgets('shows estimated coverage percentage', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.85,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.textContaining('85%'), findsOneWidget);
    });

    testWidgets('shows focus areas when provided', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.7,
            focusAreas: ['Algebra', 'Geometry'],
          ),
        ),
      ));

      expect(find.textContaining('Algebra'), findsOneWidget);
      expect(find.textContaining('Geometry'), findsOneWidget);
    });

    testWidgets('does not show focus areas section when empty', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.7,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.textContaining('Algebra'), findsNothing);
      expect(find.textContaining('Geometry'), findsNothing);
    });

    testWidgets('renders summary chips in a wrap layout', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 30,
            totalMinutes: 180,
            newTopics: 3,
            reviewTopics: 2,
            estimatedCoverage: 0.5,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.byType(Wrap), findsOneWidget);
    });

    testWidgets('renders divider', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.75,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('renders all five summary chips', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 100,
            totalMinutes: 600,
            newTopics: 8,
            reviewTopics: 4,
            estimatedCoverage: 0.85,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.textContaining('100Q'), findsOneWidget);
      expect(find.textContaining('600 min'), findsOneWidget);
      expect(find.text('8 new · Topics'), findsOneWidget);
      expect(find.text('4 review · Topics'), findsOneWidget);
      expect(find.textContaining('85%'), findsOneWidget);
    });

    // PlanSummaryCard is a pure rendering widget with no navigation callbacks,
    // so no navigation verification test is added here.
  });

  group('PlanSummaryCard Spanish locale', () {
    Widget buildSpanishApp(Widget widget) {
      return MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('es'),
        home: Scaffold(body: widget),
      );
    }

    testWidgets('shows localized question abbreviation and percentage', (tester) async {
      await tester.pumpWidget(buildSpanishApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 100,
            totalMinutes: 600,
            newTopics: 10,
            reviewTopics: 5,
            estimatedCoverage: 0.85,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.textContaining('100P'), findsOneWidget);
      expect(find.textContaining('85'), findsOneWidget);
    });

    testWidgets('shows localized new and review text', (tester) async {
      await tester.pumpWidget(buildSpanishApp(
        PlanSummaryCard(
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 3,
            reviewTopics: 2,
            estimatedCoverage: 0.6,
            focusAreas: [],
          ),
        ),
      ));

      expect(find.textContaining('3 nuevos'), findsOneWidget);
      expect(find.textContaining('2 revisión'), findsOneWidget);
    });
  });

  group('PlanSummaryCard advisor output', () {
    PlanSummary summary() => PlanSummary(
          totalQuestions: 10,
          totalMinutes: 60,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        );

    testWidgets('shows workload and pathway when advisor output is present',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: summary(),
          advisorAnalysis: const {
            'workloadEstimate': 'Moderate — 45-60 min/day',
            'pathwaySuggestion': 'Start with foundations',
          },
        ),
      ));

      expect(find.textContaining('Workload estimate'), findsOneWidget);
      expect(find.textContaining('Moderate — 45-60 min/day'), findsOneWidget);
      expect(find.textContaining('Suggested pathway'), findsOneWidget);
      expect(find.textContaining('Start with foundations'), findsOneWidget);
    });

    testWidgets('shows nothing extra when advisor output is absent',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(summary: summary()),
      ));

      expect(find.textContaining('Workload estimate'), findsNothing);
      expect(find.textContaining('Suggested pathway'), findsNothing);
    });

    testWidgets('skips blank advisor fields', (tester) async {
      await tester.pumpWidget(buildApp(
        PlanSummaryCard(
          summary: summary(),
          advisorAnalysis: const {
            'workloadEstimate': '   ',
            'pathwaySuggestion': 'Review weekly',
          },
        ),
      ));

      expect(find.textContaining('Workload estimate'), findsNothing);
      expect(find.textContaining('Suggested pathway'), findsOneWidget);
    });

    test('analysisFromPlan reads advisor_analysis from plan metadata', () {
      final plan = PersonalLearningPlan(
        studentId: 's',
        generatedAt: DateTime(2026),
        dailyPlans: const [],
        summary: summary(),
        recommendations: const [],
        metadata: const {
          'advisor_analysis': {
            'workloadEstimate': 'Light',
            'pathwaySuggestion': 'Go deeper',
          },
        },
      );

      final analysis = PlanSummaryCard.analysisFromPlan(plan);
      expect(analysis, isNotNull);
      expect(analysis!['workloadEstimate'], equals('Light'));
      expect(analysis['pathwaySuggestion'], equals('Go deeper'));
      expect(
        PlanSummaryCard.analysisFromPlan(
          plan.copyWith(metadata: const {}),
        ),
        isNull,
      );
      expect(PlanSummaryCard.analysisFromPlan(null), isNull);
    });
  });
}
