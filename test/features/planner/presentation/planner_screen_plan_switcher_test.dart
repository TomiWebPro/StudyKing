import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/presentation/planner_screen.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';

import 'planner_screen_test_helpers.dart';

void main() {
  testWidgets(
    'plan switcher ignores an active plan id absent from its items (#3341)',
    (tester) async {
      final planRepo = FakePlanRepository(
        plan: PersonalLearningPlan(
          studentId: 'test-student',
          planId: 'plan-1',
          generatedAt: DateTime.utc(2026, 1, 1),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 1,
            totalMinutes: 30,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.1,
            focusAreas: [],
          ),
          recommendations: [],
        ),
      );

      await tester.pumpWidget(
        buildPlannerTestApp(
          planRepository: planRepo,
          fixedStudentId: 'test-student',
        ),
      );
      await tester.pumpAndSettle();

      // A dangling pointer: the active id has no matching plan item. Before
      // #3341 this asserted inside DropdownButton.value.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlannerScreen)),
      );
      container.read(activePlanIdProvider.notifier).state = 'missing-id';
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final switcher = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(DropdownButton<String>),
      );
      expect(switcher, findsOneWidget);
      expect(tester.widget<DropdownButton<String>>(switcher).value, 'plan-1');
    },
  );
}
