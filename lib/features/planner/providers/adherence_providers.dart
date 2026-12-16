import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'planner_providers.dart' show plannerServiceProvider, clockProvider;

final _logger = const Logger('AdherenceProviders');

class AdherenceSummaryData {
  final double averageAdherence;
  final int totalDays;
  final int completedDays;
  final int lowAdherenceDays;
  final int currentStreak;
  final int bestStreak;
  final List<double> weeklyTrend;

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
  final service = ref.watch(plannerServiceProvider);
  final recordsResult = await service.getAdherenceRecords();
  if (recordsResult.isFailure) {
    final error = recordsResult.error ?? 'Failed to load adherence records';
    _logger.w('Failed to load adherence records: $error');
    throw Exception(error);
  }
  final records = recordsResult.data ?? [];
  if (records.isEmpty) {
    return const AdherenceSummaryData();
  }
  try {
    // Adherence records are created per finished session, so a day
    // can have several records and inactive days none. Aggregate to
    // one mean adherence value per calendar day before computing
    // any day-based stat (matches the weeklyTrend aggregation below).
    final recordsByDay = <DateTime, List<PlanAdherenceModel>>{};
    for (final record in records) {
      recordsByDay.putIfAbsent(record.date.dateOnly, () => []).add(record);
    }
    final dayScores = <DateTime, double>{};
    for (final entry in recordsByDay.entries) {
      final sum = entry.value
          .fold<double>(0, (sum, r) => sum + r.adherenceScore);
      dayScores[entry.key] = sum / entry.value.length;
    }

    final totalDays = dayScores.length;
    final completedDays =
        dayScores.values.where((score) => score >= 0.5).length;
    final lowAdherenceDays =
        dayScores.values.where((score) => score < 0.3).length;
    final averageAdherence = totalDays > 0
        ? dayScores.values.fold<double>(0, (sum, score) => sum + score) /
            totalDays
        : 0.0;

    final now = ref.watch(clockProvider).now().dateOnly;

    // Canonical streak semantics (#351): a day qualifies when its
    // mean adherence is >= 0.5; the today-or-yesterday anchor for the
    // current streak and the consecutive-run rule for the best streak
    // both come from study_streak.dart.
    final goodDays = dayScores.entries
        .where((e) => e.value >= 0.5)
        .map((e) => e.key)
        .toSet();
    // Every recorded day is evaluated: a low record today breaks the
    // good streak rather than falling back to yesterday.
    final currentStreak = currentStreakLength(
      goodDays,
      now,
      evaluatedDays: dayScores.keys.toSet(),
    );
    final bestStreak = longestStreakLength(goodDays);

    final trend = <double>[];
    for (var i = 6; i >= 0; i--) {
      // Calendar-day step: `Duration(days: i)` is an absolute 24h×i
      // span that lands on 23:00/01:00 across a DST transition and
      // can never equal the calendar midnights adherence records are
      // keyed by.
      final day = DateTime(now.year, now.month, now.day - i);
      final dayRecords = records.where(
        (r) => r.date.dateOnly == day,
      );
      if (dayRecords.isNotEmpty) {
        final sum = dayRecords.fold<double>(
          0,
          (sum, r) => sum + r.adherenceScore,
        );
        trend.add(sum / dayRecords.length);
      } else {
        trend.add(0.0);
      }
    }

    return AdherenceSummaryData(
      averageAdherence: averageAdherence,
      totalDays: totalDays,
      completedDays: completedDays,
      lowAdherenceDays: lowAdherenceDays,
      currentStreak: currentStreak,
      bestStreak: bestStreak,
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
    final metricsResult = await service.getAdherenceMetrics();
    final metrics = metricsResult.data ?? {};
    final actualMinutes = metrics['actualMinutesToday'] ?? 0;
    final actualQuestions = metrics['actualQuestionsToday'] ?? 0;

    final planResult = await service.loadExistingPlan();
    final plan = planResult.data;
    if (plan == null) {
      return TodayAdherenceData(
        actualMinutes: actualMinutes,
        actualQuestions: actualQuestions,
      );
    }

    final now = DateTime.now().dateOnly;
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
    _logger.w('Failed to load today adherence', e);
    return const TodayAdherenceData();
  }
});
