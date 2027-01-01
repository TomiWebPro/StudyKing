import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

import 'planner_screen_test_helpers.dart';

// #970: regenerate/redistribute overwrite the stored plan, so both
// app-bar commands (and the identical adherence-banner buttons) must
// ask for confirmation first and do nothing on cancel.

class _CountingOrchestrator extends FakePlanAdherenceOrchestrator {
  _CountingOrchestrator({super.adherenceDeviation});

  int suggestRegenerationCalls = 0;

  @override
  Future<Result<PersonalLearningPlan?>> suggestRegeneration({
    required String studentId,
    double? adjustmentFactor,
  }) async {
    suggestRegenerationCalls++;
    return super.suggestRegeneration(
      studentId: studentId,
      adjustmentFactor: adjustmentFactor,
    );
  }
}

class _CountingPlanRepository extends FakePlanRepository {
  int saveCalls = 0;

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    saveCalls++;
    return super.savePlan(plan);
  }
}

PersonalLearningPlan _existingPlan({List<DailyPlan>? dailyPlans}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return PersonalLearningPlan(
    studentId: 'test-student',
    generatedAt: now,
    dailyPlans: dailyPlans ??
        [
          // One past day the student missed entirely, so the app-bar
          // Redistribute has real missed minutes to move (#2132).
          DailyPlan(
            date: DateTime(today.year, today.month, today.day - 2),
            dayNumber: 1,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 10,
            targetMinutes: 60,
          ),
        ],
    summary: PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0,
      focusAreas: const [],
    ),
    recommendations: const [],
    planDurationDays: 30,
    targetMinutesPerDay: 60.0,
    targetQuestionsPerDay: 10,
  );
}

Future<void> _tapAppBarCommand(
  WidgetTester tester,
  IconData icon,
  String label,
) async {
  final iconFinder = find.byIcon(icon);
  if (iconFinder.evaluate().isNotEmpty) {
    await tester.tap(iconFinder.first);
    return;
  }
  // Compact (mobile) widths collapse commands into the overflow menu.
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
}

Finder _dialogButton(String label) {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text(label),
  );
}

/// Taps a dialog action button by label. The confirm button shares its
/// label with the dialog title (e.g. "Regenerate Plan"), so match the
/// button widget rather than the bare text.
Future<void> _tapDialogButton(WidgetTester tester, String label) async {
  final filled = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(FilledButton, label),
  );
  if (filled.evaluate().isNotEmpty) {
    await tester.tap(filled);
    return;
  }
  final textButton = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, label),
  );
  await tester.tap(textButton);
}

void main() {
  group('PlannerScreen regenerate/redistribute confirmation (#970)', () {
    late _CountingPlanRepository planRepo;
    late _CountingOrchestrator orchestrator;

    setUp(() async {
      planRepo = _CountingPlanRepository();
      orchestrator = _CountingOrchestrator();
      await planRepo.savePlan(_existingPlan());
      planRepo.saveCalls = 0;
    });

    Future<void> pumpPlanner(WidgetTester tester) async {
      await tester.pumpWidget(
        buildPlannerTestApp(
          planRepository: planRepo,
          planOrchestrator: orchestrator,
          fixedStudentId: 'test-student',
        ),
      );
      await tester.pumpAndSettle();
      // Ignore any writes the initial load performs; only count calls
      // triggered by the command under test from here on.
      planRepo.saveCalls = 0;
      orchestrator.suggestRegenerationCalls = 0;
    }

    testWidgets('regenerate asks first and cancel performs no regeneration', (
      tester,
    ) async {
      await pumpPlanner(tester);

      await _tapAppBarCommand(tester, Icons.restart_alt, 'Regenerate Plan');
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Regenerate this plan?'), findsOneWidget);
      expect(orchestrator.suggestRegenerationCalls, 0);

      await tester.tap(_dialogButton('Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(orchestrator.suggestRegenerationCalls, 0);
      expect(planRepo.saveCalls, 0);
    });

    testWidgets('regenerate confirm runs regeneration exactly once', (
      tester,
    ) async {
      await pumpPlanner(tester);

      await _tapAppBarCommand(tester, Icons.restart_alt, 'Regenerate Plan');
      await tester.pumpAndSettle();

      await _tapDialogButton(tester, 'Regenerate Plan');
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(orchestrator.suggestRegenerationCalls, 1);
    });

    testWidgets('redistribute asks first and cancel writes nothing', (
      tester,
    ) async {
      await pumpPlanner(tester);

      await _tapAppBarCommand(tester, Icons.refresh, 'Redistribute');
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.textContaining('Redistribute your missed workload?'),
        findsOneWidget,
      );
      expect(planRepo.saveCalls, 0);

      await tester.tap(_dialogButton('Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(planRepo.saveCalls, 0);
      // No success snackbar: the notifier was never invoked.
      expect(
        find.text('Missed workload redistributed over next 3 days'),
        findsNothing,
      );
    });

    testWidgets('redistribute confirm runs the redistribution', (tester) async {
      await pumpPlanner(tester);

      await _tapAppBarCommand(tester, Icons.refresh, 'Redistribute');
      await tester.pumpAndSettle();

      await _tapDialogButton(tester, 'Redistribute');
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.text('Missed workload redistributed over next 3 days'),
        findsOneWidget,
      );
    });

    testWidgets('redistribute does nothing when nothing was missed', (
      tester,
    ) async {
      await planRepo.savePlan(_existingPlan(dailyPlans: []));
      await pumpPlanner(tester);

      await _tapAppBarCommand(tester, Icons.refresh, 'Redistribute');
      await tester.pumpAndSettle();

      // No confirmation for a no-op, and no plan write.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Nothing to redistribute'), findsOneWidget);
      expect(planRepo.saveCalls, 0);
    });

    testWidgets('redistribute moves the full missed amount across days', (
      tester,
    ) async {
      // Three missed past days at 60 min each = 180 missed minutes; the old
      // code always pushed exactly one day's target (60).
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      await planRepo.savePlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
        dailyPlans: [
          for (var i = 1; i <= 3; i++)
            DailyPlan(
              date: DateTime(today.year, today.month, today.day - i),
              dayNumber: i,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
          for (var i = 1; i <= 2; i++)
            DailyPlan(
              date: DateTime(today.year, today.month, today.day + i),
              dayNumber: 3 + i,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 400,
            ),
        ],
        summary: PlanSummary(
          totalQuestions: 50,
          totalMinutes: 980,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0,
          focusAreas: const [],
        ),
        recommendations: const [],
        planDurationDays: 5,
        targetMinutesPerDay: 60,
        targetQuestionsPerDay: 10,
      ));
      await pumpPlanner(tester);

      await _tapAppBarCommand(tester, Icons.refresh, 'Redistribute');
      await tester.pumpAndSettle();
      await _tapDialogButton(tester, 'Redistribute');
      await tester.pumpAndSettle();

      final saved = (await planRepo.loadPlan('test-student')).data!;
      final added = saved.dailyPlans
          .where((d) => d.date.isAfter(today))
          .fold<int>(0, (sum, d) => sum + d.targetMinutes - 400);
      expect(added, 180);
    });

    testWidgets('adherence banner regenerate also requires confirmation', (
      tester,
    ) async {
      final bannerOrchestrator = _CountingOrchestrator(
        adherenceDeviation: const AdherenceDeviation(
          requiresRegeneration: true,
          message: 'You are behind schedule',
        ),
      );
      await tester.pumpWidget(
        buildPlannerTestApp(
          planRepository: planRepo,
          planOrchestrator: bannerOrchestrator,
          fixedStudentId: 'test-student',
        ),
      );
      await tester.pumpAndSettle();
      bannerOrchestrator.suggestRegenerationCalls = 0;

      expect(find.text('You are behind schedule'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('You are behind schedule'),
            matching: find.byType(Container),
          ),
          matching: find.text('Regenerate Plan'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(bannerOrchestrator.suggestRegenerationCalls, 0);

      await tester.tap(_dialogButton('Cancel'));
      await tester.pumpAndSettle();
      expect(bannerOrchestrator.suggestRegenerationCalls, 0);
    });
  });
}
