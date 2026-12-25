import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'planner_screen_test_helpers.dart';

void main() {
  testWidgets('plan switcher shows a retry affordance when the plan list fails',
      (tester) async {
    var fail = true;
    final plan = PersonalLearningPlan(
      studentId: 'test-student',
      generatedAt: DateTime.now(),
      dailyPlans: const [],
      summary: PlanSummary(
        totalQuestions: 10,
        totalMinutes: 60,
        newTopics: 1,
        reviewTopics: 0,
        estimatedCoverage: 0.5,
        focusAreas: const [],
      ),
      recommendations: const [],
    );

    await tester.pumpWidget(buildPlannerTestApp(extraOverrides: [
      plansProvider.overrideWith((ref) async {
        if (fail) throw Exception('plan list failed');
        return [plan];
      }),
    ]));
    await tester.pumpAndSettle();

    // Failed read: an error affordance, not a silently hidden switcher.
    expect(find.byTooltip('Retry'), findsOneWidget);
    expect(find.byTooltip('Switch study plan'), findsNothing);

    fail = false;
    await tester.tap(find.byTooltip('Retry'));
    await tester.pumpAndSettle();

    // Retry recovered: the switcher is back and the error is gone.
    expect(find.byTooltip('Retry'), findsNothing);
    expect(find.byTooltip('Switch study plan'), findsOneWidget);
  });

  testWidgets('plan switcher stays hidden for a genuinely empty plan list',
      (tester) async {
    await tester.pumpWidget(buildPlannerTestApp());

    await tester.pumpAndSettle();

    expect(find.byTooltip('Retry'), findsNothing);
    expect(find.byTooltip('Switch study plan'), findsNothing);
  });
}
