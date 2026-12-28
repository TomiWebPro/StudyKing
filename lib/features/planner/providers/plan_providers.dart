import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'plan_completion.dart';
import 'planner_providers.dart' show plannerServiceProvider, activePlanIdProvider, clockProvider;
import 'day_boundary_providers.dart' show dayBoundaryProvider;

abstract final class _PlanProviders {
  static final Logger _logger = const Logger('PlanProviders');
}

/// Thrown when [planProgressProvider] cannot compute real progress because a
/// required read failed. The provider surfaces it as an `AsyncError` so the UI
/// shows its retry state instead of fabricated zero progress (#1342,
/// architect-marker: fabricated-metrics-default).
class PlanProgressException implements Exception {
  final String message;
  const PlanProgressException(this.message);

  @override
  String toString() => 'PlanProgressException: $message';
}

class PlanProgressData {
  final int plannedMinutesToday;
  final int actualMinutesToday;
  final int plannedQuestionsToday;
  final int actualQuestionsToday;
  final double todayProgress;
  final int totalPlanDays;
  final int completedDays;
  final double cumulativeProgress;
  final List<DailyProgress> weeklyProgress;

  const PlanProgressData({
    this.plannedMinutesToday = 0,
    this.actualMinutesToday = 0,
    this.plannedQuestionsToday = 0,
    this.actualQuestionsToday = 0,
    this.todayProgress = 0.0,
    this.totalPlanDays = 0,
    this.completedDays = 0,
    this.cumulativeProgress = 0.0,
    this.weeklyProgress = const [],
  });
}

class DailyProgress {
  final DateTime date;
  final int plannedMinutes;
  final int actualMinutes;

  const DailyProgress({
    required this.date,
    this.plannedMinutes = 0,
    this.actualMinutes = 0,
  });
}

/// Monotonic counter bumped after every successful plan mutation (notifier
/// actions and agent-tool writes). `planProgressProvider` watches it so the
/// progress card recomputes instead of serving a stale cached future until
/// the app restarts or the active plan changes (#2122).
final planRevisionProvider = StateProvider<int>((ref) => 0);

final planProgressProvider = FutureProvider<PlanProgressData>((ref) async {
  ref.watch(planRevisionProvider);
  ref.watch(activePlanIdProvider);
  final service = ref.watch(plannerServiceProvider);
  final planResult = await service.loadExistingPlan();
  if (planResult.isFailure) {
    // Same rule as the metrics read below (#1342): a failed plan read must
    // not render as the healthy "no plan" zero ring (#526). Master's #3925
    // surfaces the same failure as StateError; this branch keeps the more
    // specific PlanProgressException while preserving that AsyncError
    // behavior (the section's retry branch).
    _PlanProviders._logger.w(
      'Failed to load existing plan for plan progress',
      planResult.error,
    );
    throw PlanProgressException(planResult.error ?? 'Unknown error');
  }
  final plan = planResult.data;
  if (plan == null) return const PlanProgressData();

  // Watching the day boundary (not sampling the clock once) recomputes
  // "today" after midnight while the process keeps running (#1945).
  final todayStart = ref.watch(dayBoundaryProvider);

  int plannedMinutesToday = 0;
  int plannedQuestionsToday = 0;
  for (final day in plan.dailyPlans) {
    final dDay = day.date.dateOnly;
    if (dDay == todayStart) {
      plannedMinutesToday = day.targetMinutes;
      plannedQuestionsToday = day.targetQuestions;
      break;
    }
  }

  final metricsResult = await service.getAdherenceMetrics();
  if (metricsResult.isFailure) {
    // Never default a failed metrics read to zero (#1342): that would show a
    // healthy "nothing done" ring and never trigger a retry. Surface the
    // failure as an explicit provider error instead.
    _PlanProviders._logger.w(
      'Failed to load adherence metrics for plan progress',
      metricsResult.error,
    );
    throw PlanProgressException(metricsResult.error ?? 'Unknown error');
  }
  final metrics = metricsResult.data ?? <String, int>{};
  final actualMinutesToday = metrics['actualMinutesToday'];
  final actualQuestionsToday = metrics['actualQuestionsToday'];
  if (actualMinutesToday == null || actualQuestionsToday == null) {
    _PlanProviders._logger.w('Adherence metrics missing required entries: $metrics');
    throw const PlanProgressException(
      'Adherence metrics missing required entries',
    );
  }

  final todayProgress = plannedMinutesToday > 0
      ? (actualMinutesToday / plannedMinutesToday).clamp(0.0, 1.5)
      : 0.0;

  final adherenceRecordsResult = await service.getAdherenceRecords();
  if (adherenceRecordsResult.isFailure) {
    // Same rule as the metrics read (#1342): a failed records read must not
    // render as an empty week. Log and surface it as a provider error.
    _PlanProviders._logger.w(
      'Failed to load adherence records for plan progress',
      adherenceRecordsResult.error,
    );
    throw PlanProgressException(
      adherenceRecordsResult.error ?? 'Unknown error',
    );
  }
  final adherenceRecords = adherenceRecordsResult.data ?? [];

  final weeklyProgress = <DailyProgress>[];
  for (var i = 6; i >= 0; i--) {
    // Calendar-day step: `Duration(days: i)` is an absolute
    // 24h×i span that lands on 23:00/01:00 across a DST
    // transition and can never equal the calendar midnights
    // plan days and adherence records are keyed by.
    final day = DateTime(todayStart.year, todayStart.month, todayStart.day - i);
    var pMin = 0;
    var aMin = 0;
    for (final dp in plan.dailyPlans) {
      final dDay = dp.date.dateOnly;
      if (dDay == day) {
        pMin = dp.targetMinutes;
        break;
      }
    }
    for (final r in adherenceRecords) {
      final rDay = r.date.dateOnly;
      if (rDay == day) {
        aMin += r.actualMinutes;
      }
    }
    weeklyProgress.add(DailyProgress(
      date: day,
      plannedMinutes: pMin,
      actualMinutes: aMin,
    ));
  }

  // One shared definition of a completed day (#521, #522, #566): the
  // canonical aggregator over the plan days and their adherence rows, so a
  // single good record cannot mask several bad ones on the same day and
  // record order cannot flip the result. Rest days are neutral there but
  // count as done here once arrived: a rest day is not a missed day, so it
  // must not lower the progress ring, and a future rest day has not been
  // "completed" yet (#670).
  final completedDayDates = completedPlanDays(
    // Off-plan rows carry no adherence (#2629).
    records: adherenceRecords.where((m) => m.countsTowardAdherence),
    planDays: plan.dailyPlans,
    clock: ref.watch(clockProvider),
  );
  final completedDays = plan.dailyPlans
      .where(
        (d) =>
            (d.isRestDay && !d.date.dateOnly.isAfter(todayStart)) ||
            completedDayDates.contains(d.date.dateOnly),
      )
      .length;

  final totalPlanDays = plan.dailyPlans.length;
  final cumulativeProgress = totalPlanDays > 0 ? completedDays / totalPlanDays : 0.0;

  return PlanProgressData(
    plannedMinutesToday: plannedMinutesToday,
    actualMinutesToday: actualMinutesToday,
    plannedQuestionsToday: plannedQuestionsToday,
    actualQuestionsToday: actualQuestionsToday,
    todayProgress: todayProgress,
    totalPlanDays: totalPlanDays,
    completedDays: completedDays,
    cumulativeProgress: cumulativeProgress,
    weeklyProgress: weeklyProgress,
  );
});
