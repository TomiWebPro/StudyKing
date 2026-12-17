import '../errors/result.dart';
import '../utils/logger.dart';
import '../utils/study_utils.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import '../utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import '../../l10n/generated/app_localizations.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'mastery_graph_service.dart';
import 'student_id_service.dart';

class AdherenceDeviation {
  final int consecutiveLowDays;
  final double averageAdherence;

  /// Minutes actually missed over the consecutive low-adherence window:
  /// sum of `max(0, planned - actual)` using each affected day's own target
  /// (never the plan's global daily target). Computed by
  /// [PlanAdherenceOrchestrator.checkAdherence]; 0 when no shortfall data
  /// is available.
  final int missedMinutes;
  final bool requiresRegeneration;
  final bool requiresEscalation;
  final String message;

  const AdherenceDeviation({
    this.consecutiveLowDays = 0,
    this.averageAdherence = 1.0,
    this.missedMinutes = 0,
    this.requiresRegeneration = false,
    this.requiresEscalation = false,
    this.message = '',
  });
}

class AbsenceDeviation extends AdherenceDeviation {
  final int daysSinceLastActivity;

  const AbsenceDeviation({
    this.daysSinceLastActivity = 0,
    super.missedMinutes = 0,
    super.requiresRegeneration = true,
    super.requiresEscalation = true,
    super.message = '',
  }) : super(consecutiveLowDays: 0, averageAdherence: 0.0);
}

class PlanAdherenceOrchestrator {
  static final Logger _logger = const Logger('PlanAdherenceOrchestrator');
  final PlanAdherenceRepository _adherenceRepository;

  PlanAdherenceRepository get adherenceRepository => _adherenceRepository;
  final PlanRepository _planRepository;
  final PersonalLearningPlanService _planService;
  final StudentIdService? _studentIdService;
  AppLocalizations? _l10n;

  PlanAdherenceOrchestrator({
    PlanAdherenceRepository? adherenceRepository,
    PlanRepository? planRepository,
    PersonalLearningPlanService? planService,
    MasteryGraphService? masteryService,
    AppLocalizations? l10n,
    StudentIdService? studentIdService,
  })  : _adherenceRepository = adherenceRepository ?? PlanAdherenceRepository(),
        _planRepository = planRepository ?? PlanRepository(),
        _planService = planService ?? PersonalLearningPlanService(l10n: l10n),
        _studentIdService = studentIdService,
        _l10n = l10n;

  /// Updates the [AppLocalizations] used for adherence deviation and daily
  /// feedback messages. Called when the app locale changes (see
  /// `l10nProvider`), mirroring `StudyProgressTracker.updateLocalization`.
  void updateLocalization(AppLocalizations l10n) {
    _l10n = l10n;
    _planService.updateLocalization(l10n);
  }

  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    try {
      await _adherenceRepository.init();

      final studentIdService = _studentIdService ?? StudentIdService.shared;
      await studentIdService.init();
      final daysSinceLastActivity = studentIdService.getDaysSinceLastActivity();

      if (daysSinceLastActivity >= 3) {
        final absenceDeviation = AbsenceDeviation(
          daysSinceLastActivity: daysSinceLastActivity,
          message: _l10n?.absenceDetectedBody(daysSinceLastActivity)
              ?? 'You haven\'t used StudyKing in $daysSinceLastActivity days. '
                 'How would you like to proceed?',
        );
        return Result.success(absenceDeviation);
      }

      final lowDaysResult = await _adherenceRepository.getConsecutiveLowAdherenceDays(studentId);
      final avgAdherenceResult = await _adherenceRepository.getAverageAdherence(studentId);
      final lowDays = lowDaysResult.data ?? 0;
      final avgAdherence = avgAdherenceResult.data ?? 0.0;
      final missedMinutes =
          await _computeMissedMinutes(studentId, lowDays);

      AdherenceDeviation result;
      if (lowDays >= 7) {
        result = AdherenceDeviation(
          consecutiveLowDays: lowDays,
          averageAdherence: avgAdherence,
          missedMinutes: missedMinutes,
          requiresRegeneration: true,
          requiresEscalation: true,
          message: _l10n?.adherenceLowDaysAdjust(lowDays)
              ?? 'You have had $lowDays consecutive days of low adherence. '
                 'Consider adjusting your study plan or discussing with your mentor.',
        );
      } else if (lowDays >= 3) {
        result = AdherenceDeviation(
          consecutiveLowDays: lowDays,
          averageAdherence: avgAdherence,
          missedMinutes: missedMinutes,
          requiresRegeneration: true,
          requiresEscalation: false,
          message: _l10n?.adherenceLowDaysRegenerate(lowDays)
              ?? 'You have had $lowDays consecutive days of low adherence. '
                 'Would you like to regenerate your plan with adjusted targets?',
        );
      } else {
        result = AdherenceDeviation(
          consecutiveLowDays: lowDays,
          averageAdherence: avgAdherence,
          missedMinutes: missedMinutes,
          requiresRegeneration: false,
          requiresEscalation: false,
          message: '',
        );
      }

      return Result.success(result);
    } catch (e) {
      _logger.w('checkAdherence failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Minutes missed over the current low-adherence streak: for each day in
  /// the streak (same calendar-day walk as
  /// [PlanAdherenceRepository.getConsecutiveLowAdherenceDays]), add
  /// `max(0, planned - actual)` using that day's own target — the record's
  /// planned minutes, else the plan's per-day target for that date (0 on
  /// rest days). Only when a day has no planned-minutes data at all does it
  /// fall back to `plan.targetMinutesPerDay * (1 - dayScore)`; the global
  /// daily target alone is never used as the missed amount.
  Future<int> _computeMissedMinutes(String studentId, int lowDays) async {
    if (lowDays <= 0) return 0;
    try {
      final recordsResult = await _adherenceRepository.getByStudent(studentId);
      final records = recordsResult.data ?? [];
      if (records.isEmpty) return 0;

      final planResult = await _planRepository.loadPlan(studentId);
      final plan = planResult.data;
      final planTargetByDay = <DateTime, int>{
        for (final day in plan?.dailyPlans ?? const <DailyPlan>[])
          day.date.dateOnly: day.targetMinutes,
      };

      // Collapse per-session records to one entry per calendar day:
      // actuals sum across sessions, planned is the day target (max, not
      // sum — legacy rows each stored the whole-day target), and the day
      // score is the mean adherenceScore (mirrors the repository streak).
      final plannedByDay = <DateTime, int>{};
      final actualByDay = <DateTime, int>{};
      final scoreSumByDay = <DateTime, double>{};
      final countByDay = <DateTime, int>{};
      for (final record in records) {
        final day = record.date.dateOnly;
        final planned = plannedByDay[day] ?? 0;
        if (record.plannedMinutes > planned) {
          plannedByDay[day] = record.plannedMinutes;
        }
        actualByDay[day] = (actualByDay[day] ?? 0) + record.actualMinutes;
        scoreSumByDay[day] = (scoreSumByDay[day] ?? 0.0) + record.adherenceScore;
        countByDay[day] = (countByDay[day] ?? 0) + 1;
      }

      var expected = DateTime.now().dateOnly;
      if (!scoreSumByDay.containsKey(expected)) {
        expected = DateTime(expected.year, expected.month, expected.day - 1);
      }

      var missed = 0;
      var streak = 0;
      while (streak < lowDays) {
        final scoreSum = scoreSumByDay[expected];
        if (scoreSum == null) break;
        final dayScore = scoreSum / countByDay[expected]!;
        if (dayScore >= 0.5) break;

        final recordedPlanned = plannedByDay[expected] ?? 0;
        final dayPlanned = recordedPlanned > 0
            ? recordedPlanned
            : planTargetByDay[expected];
        if (dayPlanned != null) {
          final shortfall = dayPlanned - (actualByDay[expected] ?? 0);
          if (shortfall > 0) missed += shortfall;
        } else if (plan != null) {
          missed += ((1 - dayScore.clamp(0.0, 1.0)) *
                  plan.targetMinutesPerDay)
              .round();
        }

        streak++;
        expected = DateTime(expected.year, expected.month, expected.day - 1);
      }
      return missed;
    } catch (e) {
      _logger.w('_computeMissedMinutes failed for $studentId', e);
      return 0;
    }
  }

  Future<Result<PersonalLearningPlan?>> suggestRegeneration({
    required String studentId,
    double? adjustmentFactor,
  }) async {
    try {
      final planInitResult = await _planRepository.init();
      if (planInitResult.isFailure) {
        _logger.w('suggestRegeneration failed to init plan repository',
            planInitResult.error);
        return Result.failure(
            planInitResult.error ?? 'Failed to init plan repository');
      }
      final existingResult = await _planRepository.loadPlan(studentId);
      if (existingResult.isFailure) {
        _logger.w('suggestRegeneration failed to load existing plan',
            existingResult.error);
        return Result.failure(
            existingResult.error ?? 'Failed to load existing plan');
      }
      final existingPlan = existingResult.data;

      double adjustedFactor;
      if (adjustmentFactor != null) {
        adjustedFactor = adjustmentFactor;
      } else {
        final factorResult = await _calculateAdjustmentFactor(studentId);
        if (factorResult.isFailure) {
          _logger.w('suggestRegeneration failed to calculate adjustment '
              'factor', factorResult.error);
          return Result.failure(factorResult.error ??
              'Failed to calculate adjustment factor');
        }
        adjustedFactor = factorResult.data ?? 1.0;
      }

      // Regeneration must update the plan the student already has, not
      // restart a generic one: keep its remaining duration (anchored on the
      // original end date) and its rest-day configuration (#2548).
      final restDaySettings = _restDaySettingsFor(existingPlan);
      final adjustedConfig = PlanGenerationConfig(
        planDurationDays: _remainingPlanDays(existingPlan),
        targetMinutesPerDay: (existingPlan?.targetMinutesPerDay ?? 30.0) * adjustedFactor,
        targetQuestionsPerDay: ((existingPlan?.targetQuestionsPerDay ?? 15) * adjustedFactor).round().clamp(5, 50),
        masteryThreshold: 0.8,
        maxQuestionsPerTopic: 10,
        includeRestDays: restDaySettings.includeRestDays,
        restDayFrequency: restDaySettings.restDayFrequency,
      );

      final previousConfig = _planService.config;
      _planService.config = adjustedConfig;
      try {
        final syllabusGoals =
            existingPlan?.syllabusGoals ?? const <SyllabusGoal>[];
        final generated = syllabusGoals.isNotEmpty
            ? await _planService.generatePlanFromSyllabus(
                studentId: studentId,
                syllabusGoals: syllabusGoals,
              )
            : await _planService.generatePlan(studentId);
        if (generated.isFailure ||
            generated.data == null ||
            existingPlan == null) {
          return generated;
        }
        return await _preservePlanIdentity(
          regenerated: generated.data!,
          existing: existingPlan,
          restDaySettings: restDaySettings,
        );
      } finally {
        _planService.config = previousConfig;
      }
    } catch (e) {
      _logger.w('suggestRegeneration failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Saves [regenerated] under [existing]'s identity (plan id, name and
  /// merged metadata) so an adherence-driven regeneration updates the plan
  /// in place instead of leaving an anonymous generic plan and losing the
  /// active plan's metadata (#2548).
  Future<Result<PersonalLearningPlan>> _preservePlanIdentity({
    required PersonalLearningPlan regenerated,
    required PersonalLearningPlan existing,
    required ({bool includeRestDays, int restDayFrequency}) restDaySettings,
  }) async {
    final metadata = <String, dynamic>{
      ...?existing.metadata,
      ...?regenerated.metadata,
      'include_rest_days': restDaySettings.includeRestDays,
      'rest_day_frequency': restDaySettings.restDayFrequency,
    };
    final preserved = regenerated.copyWith(
      planId: existing.planId,
      name: existing.name,
      metadata: metadata,
    );
    final saveResult = await _planRepository.savePlan(preserved);
    if (saveResult.isFailure) {
      _logger.w('suggestRegeneration failed to save regenerated plan',
          saveResult.error);
      return Result.failure(
          saveResult.error ?? 'Failed to save regenerated plan');
    }
    return Result.success(preserved);
  }

  /// Days left in [plan]'s schedule, anchored on its original end date so a
  /// regeneration on day 100 of a 180-day plan does not silently move the
  /// end 100 days out. Falls back to the configured duration when the plan
  /// has no daily plans or has already ended.
  int _remainingPlanDays(PersonalLearningPlan? plan) {
    if (plan == null) return 7;
    if (plan.dailyPlans.isEmpty) return plan.planDurationDays;
    var endDate = plan.dailyPlans.first.date.dateOnly;
    for (final day in plan.dailyPlans) {
      final date = day.date.dateOnly;
      if (date.isAfter(endDate)) endDate = date;
    }
    final today = DateTime.now().dateOnly;
    final remaining = _calendarDaysBetween(today, endDate) + 1;
    if (remaining < 1) return plan.planDurationDays;
    return remaining;
  }

  int _calendarDaysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }

  /// Rest-day configuration of [plan]: the values a previous regeneration
  /// persisted in metadata when available, otherwise inferred from the
  /// plan's own rest days. A plan with no rest days stays rest-free instead
  /// of being forced back to weekly rest days (#2548).
  ({bool includeRestDays, int restDayFrequency}) _restDaySettingsFor(
      PersonalLearningPlan? plan) {
    if (plan == null) {
      return (includeRestDays: true, restDayFrequency: 7);
    }
    final storedInclude = plan.metadata?['include_rest_days'];
    final storedFrequency = plan.metadata?['rest_day_frequency'];
    if (storedInclude is bool && storedFrequency is int && storedFrequency > 0) {
      return (
        includeRestDays: storedInclude,
        restDayFrequency: storedFrequency,
      );
    }
    final restDayNumbers = plan.dailyPlans
        .where((d) => d.isRestDay)
        .map((d) => d.dayNumber)
        .toList()
      ..sort();
    if (restDayNumbers.isEmpty) {
      return (
        includeRestDays: false,
        restDayFrequency: plan.planDurationDays,
      );
    }
    final gaps = <int>[
      for (var i = 1; i < restDayNumbers.length; i++)
        if (restDayNumbers[i] - restDayNumbers[i - 1] > 0)
          restDayNumbers[i] - restDayNumbers[i - 1],
    ];
    var frequency = restDayNumbers.first;
    if (gaps.isNotEmpty) {
      // Generated plans rest every `frequency` days, so the most common gap
      // between rest days is the configured frequency; ties prefer the
      // larger gap (a stray manual rest day shortens one gap only).
      final counts = <int, int>{};
      for (final gap in gaps) {
        counts[gap] = (counts[gap] ?? 0) + 1;
      }
      final sortedGaps = counts.keys.toList()..sort();
      var best = sortedGaps.first;
      for (final gap in sortedGaps) {
        if (counts[gap]! >= counts[best]!) best = gap;
      }
      frequency = best;
    }
    return (
      includeRestDays: true,
      restDayFrequency: frequency.clamp(1, 365),
    );
  }

  Future<Result<Map<String, dynamic>>> getAdherenceReport(String studentId) async {
    try {
      await _adherenceRepository.init();
      final metricsResult = await _adherenceRepository.getByStudent(studentId);
      final metrics = metricsResult.data ?? [];
      if (metrics.isEmpty) {
        return Result.success({
          'totalDays': 0,
          'averageAdherence': 0.0,
          'lowAdherenceDays': 0,
          'weeklyTrend': <double>[],
        });
      }

      final avgAdherence = metrics.fold<double>(0.0, (s, m) => s + m.adherenceScore) / metrics.length;
      final lowDays = metrics.where((m) => m.adherenceScore < lowAdherenceThreshold).length;
      final weeklyResult = await _adherenceRepository.getWeekly(studentId);
      final weekly = weeklyResult.data ?? [];
      final weeklyTrend = weekly.map((m) => m.adherenceScore).toList();

      return Result.success({
        'totalDays': metrics.length,
        'averageAdherence': avgAdherence,
        'lowAdherenceDays': lowDays,
        'weeklyTrend': weeklyTrend,
      });
    } catch (e) {
      _logger.w('getAdherenceReport failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Provides per-day real-time adherence feedback after a session.
  /// Returns a message like "You studied 20min today vs 45min planned (44%).
  /// Want to adjust tomorrow's target?"
  Future<Result<String?>> getDailyAdherenceFeedback(String studentId) async {
    try {
      await _planRepository.init();
      final planResult = await _planRepository.loadPlan(studentId);
      if (planResult.isFailure) {
        _logger.w('getDailyAdherenceFeedback failed', planResult.error);
        return Result.failure(planResult.error);
      }
      final plan = planResult.data;
      if (plan == null) return Result.success(null);

      await _adherenceRepository.init();
      final today = DateTime.now();
      final todayStart = today.dateOnly;

      int plannedMinutes = 0;
      int plannedQuestions = 0;
      for (final day in plan.dailyPlans) {
        final dDay = day.date.dateOnly;
        if (dDay == todayStart) {
          plannedMinutes = day.targetMinutes;
          plannedQuestions = day.targetQuestions;
          break;
        }
      }

      final todayResult = await _adherenceRepository.getByStudent(studentId);
      if (todayResult.isFailure) {
        _logger.w('getDailyAdherenceFeedback failed', todayResult.error);
        return Result.failure(todayResult.error);
      }
      final todayRecords = todayResult.data ?? [];
      int actualMinutes = 0;
      int actualQuestions = 0;
      for (final r in todayRecords) {
        final rDay = r.date.dateOnly;
        if (rDay == todayStart) {
          actualMinutes += r.actualMinutes;
          actualQuestions += r.actualQuestions;
        }
      }

      if (plannedMinutes == 0 && plannedQuestions == 0) return Result.success(null);

      // Only dimensions with a positive target carry weight: an unplanned
      // dimension must not contribute a full 1.0 and mask low adherence
      // (#1599). With a single target the remaining dimension owns the whole
      // ratio; with both, keep the 60/40 minutes/questions split.
      final double overallRatio;
      if (plannedMinutes > 0 && plannedQuestions > 0) {
        overallRatio = (actualMinutes / plannedMinutes * 0.6 +
                actualQuestions / plannedQuestions * 0.4)
            .clamp(0.0, 1.5)
            .toDouble();
      } else if (plannedMinutes > 0) {
        overallRatio =
            (actualMinutes / plannedMinutes).clamp(0.0, 1.5).toDouble();
      } else {
        overallRatio =
            (actualQuestions / plannedQuestions).clamp(0.0, 1.5).toDouble();
      }

      if (overallRatio < criticalAdherenceThreshold) {
        return Result.success(_l10n?.adherenceLowToday(actualMinutes, plannedMinutes)
            ?? 'You studied $actualMinutes min today vs $plannedMinutes min planned. '
               'Consider redistributing the remaining workload.');
      } else if (overallRatio < 0.7) {
        return Result.success(_l10n?.adherencePartialToday(actualMinutes, plannedMinutes)
            ?? 'You studied $actualMinutes min today vs $plannedMinutes min planned. '
               'Try to catch up with the remaining topics.');
      } else if (overallRatio > 1.2) {
        return Result.success(_l10n?.adherenceExceededToday(actualMinutes, plannedMinutes)
            ?? 'Great work! You studied $actualMinutes min vs $plannedMinutes min planned.');
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('getDailyAdherenceFeedback failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  }) async {
    try {
      final result = await _planService.recordDailyAdherence(
        studentId: studentId,
        actualQuestions: actualQuestions,
        actualMinutes: actualMinutes,
        planId: planId,
      );
      if (result.isFailure) {
        _logger.w('recordActivity failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('recordActivity failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<double>> _calculateAdjustmentFactor(String studentId) async {
    try {
      final initResult = await _adherenceRepository.init();
      if (initResult.isFailure) {
        _logger.w('_calculateAdjustmentFactor failed to init adherence '
            'repository', initResult.error);
        return Result.failure(
            initResult.error ?? 'Failed to init adherence repository');
      }
      final avgResult = await _adherenceRepository.getAverageAdherence(studentId);
      if (avgResult.isFailure) {
        _logger.w('_calculateAdjustmentFactor failed to read average '
            'adherence', avgResult.error);
        return Result.failure(
            avgResult.error ?? 'Failed to read average adherence');
      }
      final avg = avgResult.data ?? 0.0;
      if (avg <= 0.0) return Result.success(0.7);
      return Result.success((avg + 0.3).clamp(0.5, 1.0));
    } catch (e) {
      _logger.w('_calculateAdjustmentFactor failed', e);
      return Result.failure(e.toString());
    }
  }
}
