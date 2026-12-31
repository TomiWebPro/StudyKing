import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/services/adherence_day_aggregator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'planner_providers.dart'
    show plannerServiceProvider, clockProvider, activePlanIdProvider;

final _logger = const Logger('AdherenceProviders');

class AdherenceSummaryData {
  final double averageAdherence;
  final int totalDays;
  final int completedDays;
  final int lowAdherenceDays;
  final int currentStreak;
  final int bestStreak;
  final List<double?> weeklyTrend;

  const AdherenceSummaryData({
    this.averageAdherence = 0.0,
    this.totalDays = 0,
    this.completedDays = 0,
    this.lowAdherenceDays = 0,
    this.currentStreak = 0,
    this.bestStreak = 0,
    this.weeklyTrend = const [],
  });
}

final adherenceSummaryProvider =
    FutureProvider.family<AdherenceSummaryData, String>((ref, studentId) async {
  // Recompute when the active plan switches; PlannerService.getAdherenceRecords
  // already scopes to the active plan, so this only re-binds the summary.
  ref.watch(activePlanIdProvider);
  final service = ref.watch(plannerServiceProvider);
  final recordsResult = await service.getAdherenceRecordsFor(studentId);
  if (recordsResult.isFailure) {
    final error = recordsResult.error ?? 'Failed to load adherence records';
    _logger.w('Failed to load adherence records: $error');
    throw Exception(error);
  }
  // Off-plan rows carry no adherence: excluding them here keeps them out of
  // the average, every streak and the weekly trend in one place.
  final records = (recordsResult.data ?? []).where((m) => m.countsTowardAdherence).toList();
  if (records.isEmpty) {
    return const AdherenceSummaryData();
  }
  try {
    // Rest days are neutral for adherence: the plan schedules no work
    // on them, so a rest-day session must not add an adherence day and
    // a rest day without a session must not break a streak (#520). The
    // plan is the only source that knows which days are rest days, and
    // it is read for the requested [studentId] (the provider is
    // family-keyed by it), never for the session student. A failed read
    // is surfaced, not flattened to "no rest days": silently recomputing
    // without them would break the streak exactly when storage is
    // unhealthy.
    final planResult = await service.loadExistingPlanFor(studentId);
    if (planResult.isFailure) {
      final error = planResult.error ?? 'Failed to load plan';
      _logger.w('Failed to load plan for adherence summary: $error');
      throw Exception(error);
    }
    final plan = planResult.data;
    final restDays = <DateTime>{
      if (plan != null)
        for (final day in plan.dailyPlans)
          if (day.isRestDay) day.date.dateOnly,
    };

    // Adherence records are created per finished session, so a day
    // can have several records and inactive days none. The canonical
    // aggregator collapses them to one mean per calendar day and drops
    // rest days, so this provider and the repository/plan-target path
    // share one day-based average (#521).
    final aggregator = AdherenceDayAggregator(clock: ref.watch(clockProvider));
    final days = aggregator.aggregate(
      sessions: records.map(
        (r) => AdherenceSession(
          date: r.date,
          score: r.adherenceScore,
          plannedQuestions: r.plannedQuestions,
          actualQuestions: r.actualQuestions,
          plannedMinutes: r.plannedMinutes,
          actualMinutes: r.actualMinutes,
        ),
      ),
      planDays: plan == null
          ? const []
          : [
              for (final day in plan.dailyPlans)
                AdherencePlanDay(
                  date: day.date,
                  targetQuestions: day.targetQuestions,
                  targetMinutes: day.targetMinutes,
                  isRestDay: day.isRestDay,
                ),
            ],
    );
    final dayScores = <DateTime, double>{
      for (final day in days)
        if (day.countsForStats) day.date: day.score,
    };
    if (dayScores.isEmpty) {
      return const AdherenceSummaryData();
    }

    final totalDays = dayScores.length;
    final completedDays = dayScores.values
        .where(PlanAdherenceRepository.isDayCompleted)
        .length;
    final lowAdherenceDays =
        dayScores.values.where((score) => score < lowAdherenceThreshold).length;
    final averageAdherence = aggregator.averageScore(days);

    final now = ref.watch(clockProvider).now().dateOnly;

    // Streak semantics (rest days neutral, in-progress grace for today)
    // live in the shared day walk so the summary and the plan
    // regeneration trigger cannot disagree about the same week.
    final streaks = adherenceStreaks(
      dayScores,
      now,
      restDays: restDays,
      threshold: lowAdherenceThreshold,
    );

    // A day without a counted record is null ("no data"), not 0 % (#4056).
    final trend = <double?>[];
    for (var i = 6; i >= 0; i--) {
      // Calendar-day step: `Duration(days: i)` is an absolute 24h×i
      // span that lands on 23:00/01:00 across a DST transition and
      // can never equal the calendar midnights adherence records are
      // keyed by.
      final day = DateTime(now.year, now.month, now.day - i);
      trend.add(dayScores[day]);
    }

    return AdherenceSummaryData(
      averageAdherence: averageAdherence,
      totalDays: totalDays,
      completedDays: completedDays,
      lowAdherenceDays: lowAdherenceDays,
      currentStreak: streaks.current,
      bestStreak: streaks.best,
      weeklyTrend: trend,
    );
  } catch (e) {
    _logger.w('Failed to compute adherence summary', e);
    rethrow;
  }
});

class TodayAdherenceData {
  final int actualMinutes;
  final int actualQuestions;
  final int plannedMinutes;
  final int plannedQuestions;
  final double progress;

  const TodayAdherenceData({
    this.actualMinutes = 0,
    this.actualQuestions = 0,
    this.plannedMinutes = 0,
    this.plannedQuestions = 0,
    this.progress = 0.0,
  });
}

final todayAdherenceProvider =
    FutureProvider.family<TodayAdherenceData, String>((ref, studentId) async {
  final service = ref.watch(plannerServiceProvider);
  try {
    final metricsResult = await service.getAdherenceMetricsFor(studentId);
    if (metricsResult.isFailure) {
      final error = metricsResult.error ?? 'Failed to load adherence metrics';
      _logger.w('Failed to load adherence metrics: $error');
      throw Exception(error);
    }
    final metrics = metricsResult.data ?? {};
    final actualMinutes = metrics['actualMinutesToday'] ?? 0;
    final actualQuestions = metrics['actualQuestionsToday'] ?? 0;

    final planResult = await service.loadExistingPlanFor(studentId);
    if (planResult.isFailure) {
      final error = planResult.error ?? 'Failed to load plan';
      _logger.w('Failed to load plan for today adherence: $error');
      throw Exception(error);
    }
    final plan = planResult.data;
    if (plan == null) {
      return TodayAdherenceData(
        actualMinutes: actualMinutes,
        actualQuestions: actualQuestions,
      );
    }

    // Same injected clock as adherenceSummaryProvider above: both must
    // agree on what "today" is so a pinned test date (or a DST boundary)
    // resolves the plan day identically.
    final now = ref.watch(clockProvider).now().dateOnly;
    int plannedMinutes = 0;
    int plannedQuestions = 0;
    for (final day in plan.dailyPlans) {
      if (day.date.dateOnly == now) {
        plannedMinutes = day.targetMinutes;
        plannedQuestions = day.targetQuestions;
        break;
      }
    }

    final progress = plannedMinutes > 0
        ? (actualMinutes / plannedMinutes).clamp(0.0, 1.5)
        : 0.0;

    return TodayAdherenceData(
      actualMinutes: actualMinutes,
      actualQuestions: actualQuestions,
      plannedMinutes: plannedMinutes,
      plannedQuestions: plannedQuestions,
      progress: progress,
    );
  } catch (e) {
    // A failed read is not an idle day: surface it as an async error
    // instead of fabricating zero activity (#2368).
    _logger.w('Failed to load today adherence', e);
    rethrow;
  }
});
