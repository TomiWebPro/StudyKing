import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'planner_providers.dart' show plannerServiceProvider, activePlanIdProvider, clockProvider;

/// Unwraps today's adherence metrics without flattening a failed read to
/// zeros: zeros are kept only for a successful empty read, while a failure
/// is logged and surfaced as an error so the progress section renders its
/// retry state instead of a false "0 minutes studied today" (#2628).
class _PlanProgressMetrics {
  static final Logger _logger = const Logger('PlanProgressMetrics');

  static Map<String, int> read(Result<Map<String, int>> result) {
    if (result.isFailure) {
      final error = result.error ?? 'Failed to load adherence metrics';
      _logger.w('Failed to load adherence metrics: $error');
      throw Exception(error);
    }
    return result.data ?? <String, int>{};
  }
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

final planProgressProvider = FutureProvider<PlanProgressData>((ref) async {
  ref.watch(activePlanIdProvider);
  final service = ref.watch(plannerServiceProvider);
  final planResult = await service.loadExistingPlan();
  final plan = planResult.data;
  if (plan == null) return const PlanProgressData();

  final now = ref.watch(clockProvider).now();
  final todayStart = now.dateOnly;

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
  final metrics = _PlanProgressMetrics.read(metricsResult);
  final actualMinutesToday = metrics['actualMinutesToday'] ?? 0;
  final actualQuestionsToday = metrics['actualQuestionsToday'] ?? 0;

  final todayProgress = plannedMinutesToday > 0
      ? (actualMinutesToday / plannedMinutesToday).clamp(0.0, 1.5)
      : 0.0;

  final adherenceRecordsResult = await service.getAdherenceRecords();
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

  // Adherence records are written per finished session, so a day can
  // hold several records: aggregate to one mean score per calendar day
  // (as in adherence_providers.dart) before deciding completion, so a
  // single good record cannot mask several bad ones on the same day.
  final scoresByDay = <DateTime, double>{};
  final recordsByDay = <DateTime, List<double>>{};
  for (final r in adherenceRecords) {
    recordsByDay.putIfAbsent(r.date.dateOnly, () => []).add(r.adherenceScore);
  }
  for (final entry in recordsByDay.entries) {
    scoresByDay[entry.key] =
        entry.value.fold<double>(0, (sum, s) => sum + s) / entry.value.length;
  }
  final completedDays = plan.dailyPlans.where((d) {
    if (d.isRestDay) return true;
    final dayScore = scoresByDay[d.date.dateOnly];
    return dayScore != null && dayScore >= 0.5;
  }).length;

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
