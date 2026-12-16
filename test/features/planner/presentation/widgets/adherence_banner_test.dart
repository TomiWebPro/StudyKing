import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/presentation/widgets/adherence_banner.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _CapturingPlanService extends PersonalLearningPlanService {
  int? capturedMissedMinutes;

  @override
  Future<Result<void>> redistributeMissedWorkloadForStudent(
    String studentId,
    int missedMinutes, {
    String strategy = 'days:3',
  }) async {
    capturedMissedMinutes = missedMinutes;
    return Result.success(null);
  }
}

class _FakePlannerService extends PlannerService {
  _FakePlannerService({super.planService})
      : super(lessonAgentService: null, localeName: 'en');

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    return Result.success(null);
  }

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getMissedLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, int>>> getAdherenceMetrics() async {
    return Result.success({});
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async {
    return Result.success([]);
  }
}

Widget buildApp(Widget widget, {PlannerService? plannerService}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider
          .overrideWithValue(plannerService ?? _FakePlannerService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    ),
  );
}

PersonalLearningPlan planWithDailyTarget(double target) =>
    PersonalLearningPlan(
      studentId: 'test-student',
      generatedAt: DateTime(2026, 1, 1),
      dailyPlans: const [],
      summary: PlanSummary(
        totalQuestions: 0,
        totalMinutes: 0,
        newTopics: 0,
        reviewTopics: 0,
        estimatedCoverage: 0,
        focusAreas: const [],
      ),
      recommendations: const [],
      targetMinutesPerDay: target,
    );

void main() {
  group('AdherenceBanner', () {
    testWidgets('returns SizedBox.shrink when deviation is null', (tester) async {
      await tester.pumpWidget(buildApp(const AdherenceBanner()));
      expect(find.byType(SizedBox), findsOneWidget);
    });

    Future<_CapturingPlanService> pumpWithDeviation(
      WidgetTester tester,
      AdherenceDeviation deviation,
    ) async {
      final capturingPlanService = _CapturingPlanService();
      await tester.pumpWidget(buildApp(
        const AdherenceBanner(),
        plannerService: _FakePlannerService(planService: capturingPlanService),
      ));
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(AdherenceBanner)),
      );
      container.read(plannerProvider.notifier).currentState = PlannerState(
        // 60-min global target: the pre-fix banner passed this verbatim.
        plan: planWithDailyTarget(60),
        adherenceDeviation: deviation,
      );
      await tester.pumpAndSettle();
      return capturingPlanService;
    }

    testWidgets('redistribute passes the actual missed minutes for partial '
        'adherence (15, not the 60-min daily target)', (tester) async {
      final capturing = await pumpWithDeviation(
        tester,
        const AdherenceDeviation(
          consecutiveLowDays: 3,
          averageAdherence: 0.3,
          missedMinutes: 15,
          requiresRegeneration: true,
          message: 'Low adherence',
        ),
      );

      await tester.tap(find.text('Redistribute'));
      await tester.pumpAndSettle();
      // Confirm the destructive-action dialog (#970-#973) before the
      // redistribute is dispatched with the missed minutes.
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Redistribute'),
      ));
      await tester.pumpAndSettle();

      // The banner now gates redistribute behind the same confirmation
      // dialog as the planner app-bar commands; confirm it.
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Redistribute'),
        ),
      );
      await tester.pumpAndSettle();

      expect(capturing.capturedMissedMinutes, 15);
    });

    testWidgets('redistribute passes the full shortfall for zero adherence '
        'over several days (180)', (tester) async {
      final capturing = await pumpWithDeviation(
        tester,
        const AdherenceDeviation(
          consecutiveLowDays: 3,
          averageAdherence: 0.0,
          missedMinutes: 180,
          requiresRegeneration: true,
          message: 'Low adherence',
        ),
      );

      await tester.tap(find.text('Redistribute'));
      await tester.pumpAndSettle();
      // Confirm the destructive-action dialog (#970-#973) before the
      // redistribute is dispatched with the missed minutes.
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Redistribute'),
      ));
      await tester.pumpAndSettle();

      // The banner now gates redistribute behind the same confirmation
      // dialog as the planner app-bar commands; confirm it.
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Redistribute'),
        ),
      );
      await tester.pumpAndSettle();

      expect(capturing.capturedMissedMinutes, 180);
    });
  });
}
