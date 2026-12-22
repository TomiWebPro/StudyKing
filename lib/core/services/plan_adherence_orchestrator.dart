import '../errors/result.dart';
import '../utils/logger.dart';
import '../utils/secret_redaction.dart';
import '../utils/study_utils.dart';

import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import '../utils/study_streak.dart';
import '../utils/time_utils.dart';

import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

import '../../l10n/generated/app_localizations.dart';

import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';

import 'mastery_graph_service.dart';
import 'mastery_thresholds.dart';
import 'student_id_service.dart';

class AdherenceDeviation {
  final int consecutiveLowDays;

  /// Mean adherence over the student's recorded days (0-1), or `null` when
  /// no adherence record was read for this decision - unknown must not be
  /// rendered as a measured value (neither the old 100% default nor the
  /// 0% absence stand-in, #3774).
  final double? averageAdherence;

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
    this.averageAdherence,
    this.missedMinutes = 0,
    this.requiresRegeneration = false,
    this.requiresEscalation = false,
    this.message = '',
  });
}

class AbsenceDeviation extends AdherenceDeviation {
  final int daysSinceLastActivity;

  /// Returned when the student has been inactive for days - before any
  /// adherence record is read. `averageAdherence` therefore stays `null`
  /// (unknown) instead of inventing 0% or 100% (#3774/#1057).
  const AbsenceDeviation({
    this.daysSinceLastActivity = 0,
    super.missedMinutes = 0,
    super.requiresRegeneration = true,
    super.requiresEscalation = true,
    super.message = '',
  }) : super(consecutiveLowDays: 0);
}

class PlanAdherenceOrchestrator {
  static final Logger _logger = const Logger('PlanAdherenceOrchestrator');
  final PlanAdherenceRepository _adherenceRepository;

  PlanAdherenceRepository get adherenceRepository => _adherenceRepository;
  final PlanRepository _planRepository;
  final PlanContextRepository _planContextRepository;
  final PersonalLearningPlanService _planService;
  final StudentIdService? _studentIdService;
  AppLocalizations? _l10n;

  PlanAdherenceOrchestrator({
    PlanAdherenceRepository? adherenceRepository,
    PlanRepository? planRepository,
    PlanContextRepository? planContextRepository,
    PersonalLearningPlanService? planService,
    MasteryGraphService? masteryService,
    AppLocalizations? l10n,
    StudentIdService? studentIdService,
  }) : _adherenceRepository = adherenceRepository ?? PlanAdherenceRepository(),
       _planRepository = planRepository ?? PlanRepository(),
       _planContextRepository =
           planContextRepository ?? PlanContextRepository(),
       _planService = planService ?? PersonalLearningPlanService(l10n: l10n),
       _studentIdService = studentIdService,
       _l10n = l10n;

  /// Active plan id for [studentId] from the persisted plan-context
  /// pointer, falling back to the loaded plan's id. Null when no plan
  /// is active — callers then use the student-wide (legacy) reads.
  /// Resolution failures are logged and fall through instead of
  /// failing the adherence read.
  Future<String?> _resolveActivePlanId(String studentId) async {
    try {
      await _planContextRepository.init();
      final activeResult = await _planContextRepository.getActivePlanId(
        studentId,
      );
      final activeId = activeResult.data;
      if (activeResult.isSuccess && activeId != null && activeId.isNotEmpty) {
        return activeId;
      }
    } catch (e) {
      _logger.w('Failed to resolve active plan id from plan context', e);
    }
    try {
      final planResult = await _planRepository.loadPlan(studentId);
      final planId = planResult.data?.planId;
      if (planId != null && planId.isNotEmpty) return planId;
    } catch (e) {
      _logger.w('Failed to resolve active plan id from loaded plan', e);
    }
    return null;
  }

  // Plan-scoped adherence reads (#1800): when [planId] is null these
  // delegate to the student-wide repository methods unchanged.
  Future<Result<List<PlanAdherenceModel>>> _recordsForPlan(
    String studentId,
    String? planId,
  ) {
    return planId != null
        ? _adherenceRepository.getByPlan(studentId, planId)
        : _adherenceRepository.getByStudent(studentId);
  }

  Future<Result<double>> _averageForPlan(String studentId, String? planId) {
    return planId != null
        ? _adherenceRepository.getAverageAdherenceForPlan(studentId, planId)
        : _adherenceRepository.getAverageAdherence(studentId);
  }

  Future<Result<int>> _lowDaysForPlan(
    String studentId,
    String? planId, {
    Set<DateTime> restDays = const {},
  }) {
    return planId != null
        ? _adherenceRepository.getConsecutiveLowAdherenceDaysForPlan(
            studentId,
            planId,
            restDays: restDays,
          )
        : _adherenceRepository.getConsecutiveLowAdherenceDays(
            studentId,
            restDays: restDays,
          );
  }

  Future<Result<List<PlanAdherenceModel>>> _weeklyForPlan(
    String studentId,
    String? planId,
  ) {
    return planId != null
        ? _adherenceRepository.getWeeklyForPlan(studentId, planId)
        : _adherenceRepository.getWeekly(studentId);
  }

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
          message:
              _l10n?.absenceDetectedBody(daysSinceLastActivity) ??
              'You haven\'t used StudyKing in $daysSinceLastActivity days. '
                  'How would you like to proceed?',
        );
        return Result.success(absenceDeviation);
      }

      // Rest days are neutral for the adherence walks (#520/#3372).
      // The plan is the only source that knows them; a failed read is
      // non-fatal (#964): keep going with no rest days instead of
      // flattening the streak to zero.
      final planResult = await _planRepository.loadPlan(studentId);
      final plan = planResult.data;
      if (planResult.isFailure) {
        _logger.w(
          'checkAdherence could not load the plan for ${redactIdentifier(studentId)}',
          planResult.error,
        );
      }
      final restDays = <DateTime>{
        for (final day in plan?.dailyPlans ?? const <DailyPlan>[])
          if (day.isRestDay) day.date.dateOnly,
      };

      final planId = await _resolveActivePlanId(studentId);
      final lowDaysResult = await _lowDaysForPlan(
        studentId,
        planId,
        restDays: restDays,
      );
      if (lowDaysResult.isFailure) {
        _logger.w(
          'checkAdherence failed to read consecutive low-adherence days '
          'for ${redactIdentifier(studentId)}',
          lowDaysResult.error,
        );
        return Result.failure(
          lowDaysResult.error ??
              'Failed to read consecutive low-adherence days',
        );
      }
      final avgAdherenceResult = await _averageForPlan(studentId, planId);
      if (avgAdherenceResult.isFailure) {
        _logger.w(
          'checkAdherence failed to read average adherence for '
          '${redactIdentifier(studentId)}',
          avgAdherenceResult.error,
        );
        return Result.failure(
          avgAdherenceResult.error ?? 'Failed to read average adherence',
        );
      }
      final lowDays = lowDaysResult.data ?? 0;
      final avgAdherence = avgAdherenceResult.data ?? 0.0;
      final missedMinutesResult = await _computeMissedMinutes(
        studentId,
        lowDays,
        planId,
        plan: plan,
        restDays: restDays,
      );
      if (missedMinutesResult.isFailure) {
        _logger.w(
          'checkAdherence failed to compute missed minutes for '
          '${redactIdentifier(studentId)}',
          missedMinutesResult.error,
        );
        return Result.failure(
          missedMinutesResult.error ?? 'Failed to compute missed minutes',
        );
      }
      final missedMinutes = missedMinutesResult.data ?? 0;

      AdherenceDeviation result;
      if (lowDays >= 7) {
        result = AdherenceDeviation(
          consecutiveLowDays: lowDays,
          averageAdherence: avgAdherence,
          missedMinutes: missedMinutes,
          requiresRegeneration: true,
          requiresEscalation: true,
          message:
              _l10n?.adherenceLowDaysAdjust(lowDays) ??
              'You have had $lowDays consecutive days of low adherence. '
                  'Consider adjusting your study plan or discussing with your mentor.',
        );
      } else if (lowDays >= 3) {
        result = AdherenceDeviation(
          consecutiveLowDays: lowDays,
          averageAdherence: avgAdherence,
          missedMinutes: missedMinutes,
          requiresRegeneration: true,
          requiresEscalation: false,
          message:
              _l10n?.adherenceLowDaysRegenerate(lowDays) ??
              'You have had $lowDays consecutive days of low adherence. '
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
  /// the streak (same complete-day shared walk as
  /// [PlanAdherenceRepository.getConsecutiveLowAdherenceDays]), add
  /// `max(0, planned - actual)` using that day's own target — the record's
  /// planned minutes, else the plan's per-day target for that date (0 on
  /// rest days). Only when a day has no planned-minutes data at all does it
  /// fall back to `plan.targetMinutesPerDay * (1 - dayScore)`; the global
  /// daily target alone is never used as the missed amount.
  Future<Result<int>> _computeMissedMinutes(
    String studentId,
    int lowDays,
    String? planId, {
    PersonalLearningPlan? plan,
    Set<DateTime> restDays = const {},
  }) async {
    if (lowDays <= 0) return Result.success(0);
    try {
      final recordsResult = await _recordsForPlan(studentId, planId);
      if (recordsResult.isFailure) {
        _logger.w(
          '_computeMissedMinutes failed to read adherence records '
          'for ${redactIdentifier(studentId)}',
          recordsResult.error,
        );
        return Result.failure(
          recordsResult.error ?? 'Failed to read adherence records',
        );
      }
      final records = recordsResult.data ?? [];
      if (records.isEmpty) return Result.success(0);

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
      for (final record in records) {
        final day = record.date.dateOnly;
        final planned = plannedByDay[day] ?? 0;
        if (record.plannedMinutes > planned) {
          plannedByDay[day] = record.plannedMinutes;
        }
        actualByDay[day] = (actualByDay[day] ?? 0) + record.actualMinutes;
      }

      // Complete-day semantics (#2303): today is still accumulating
      // sessions and never counts, so the missed window mirrors the
      // repository streak exactly and cannot include a partial day the
      // streak itself excluded. The shared walk in study_streak.dart owns
      // the anchor, threshold and rest-day rules. Rest days stay neutral
      // (#520/#3372).
      final rest = restDays.map((d) => d.dateOnly).toSet();
      final dayScores = meanScoreByDay(records
          .where((r) => !rest.contains(r.date.dateOnly))
          .map((r) => (date: r.date, score: r.adherenceScore)));
      final streakDays = lowAdherenceStreakDays(dayScores, DateTime.now(),
              restDays: rest)
          .take(lowDays);

      var missed = 0;
      for (final day in streakDays) {
        final dayScore = dayScores[day]!;
        final recordedPlanned = plannedByDay[day] ?? 0;
        final dayPlanned = recordedPlanned > 0
            ? recordedPlanned
            : planTargetByDay[day];
        if (dayPlanned != null) {
          final shortfall = dayPlanned - (actualByDay[day] ?? 0);
          if (shortfall > 0) missed += shortfall;
        } else if (plan != null) {
          missed += ((1 - dayScore.clamp(0.0, 1.0)) * plan.targetMinutesPerDay)
              .round();
        }
      }
      return Result.success(missed);
    } catch (e) {
      _logger.w('_computeMissedMinutes failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<PersonalLearningPlan?>> suggestRegeneration({
    required String studentId,
    double? adjustmentFactor,
  }) async {
    try {
      final planInitResult = await _planRepository.init();
      if (planInitResult.isFailure) {
        _logger.w(
          'suggestRegeneration failed to init plan repository',
          planInitResult.error,
        );
        return Result.failure(
          planInitResult.error ?? 'Failed to init plan repository',
        );
      }
      final existingResult = await _planRepository.loadPlan(studentId);
      if (existingResult.isFailure) {
        _logger.w(
          'suggestRegeneration failed to load existing plan',
          existingResult.error,
        );
        return Result.failure(
          existingResult.error ?? 'Failed to load existing plan',
        );
      }
      final existingPlan = existingResult.data;

      double adjustedFactor;
      if (adjustmentFactor != null) {
        adjustedFactor = adjustmentFactor;
      } else {
        final factorResult = await _calculateAdjustmentFactor(studentId);
        if (factorResult.isFailure) {
          _logger.w(
            'suggestRegeneration failed to calculate adjustment '
            'factor',
            factorResult.error,
          );
          return Result.failure(
            factorResult.error ?? 'Failed to calculate adjustment factor',
          );
        }
        adjustedFactor = factorResult.data ?? 1.0;
      }

      final adjustedConfig = PlanGenerationConfig(
        planDurationDays: existingPlan?.planDurationDays ?? 7,
        targetMinutesPerDay:
            (existingPlan?.targetMinutesPerDay ?? 30.0) * adjustedFactor,
        targetQuestionsPerDay:
            ((existingPlan?.targetQuestionsPerDay ?? 15) * adjustedFactor)
                .round()
                .clamp(5, 50),
        masteryThreshold: MasteryThresholds.defaultThreshold,
        maxQuestionsPerTopic: 10,
        includeRestDays: true,
        restDayFrequency: 7,
      );

      final previousConfig = _planService.config;
      _planService.config = adjustedConfig;
      try {
        return await _planService.generatePlan(studentId);
      } finally {
        _planService.config = previousConfig;
      }
    } catch (e) {
      _logger.w('suggestRegeneration failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<Map<String, dynamic>>> getAdherenceReport(
    String studentId,
  ) async {
    try {
      await _adherenceRepository.init();
      final planId = await _resolveActivePlanId(studentId);
      final metricsResult = await _recordsForPlan(studentId, planId);
      if (metricsResult.isFailure) {
        _logger.w(
          'getAdherenceReport failed to read adherence records for $studentId',
          metricsResult.error,
        );
        return Result.failure(
          metricsResult.error ?? 'Failed to read adherence records',
        );
      }
      final metrics = metricsResult.data ?? [];
      if (metrics.isEmpty) {
        return Result.success({
          'totalDays': 0,
          'averageAdherence': 0.0,
          'lowAdherenceDays': 0,
          'weeklyTrend': <double>[],
        });
      }

      // Adherence rows are written per finished session (several per day),
      // so collapse to one mean score per calendar day before computing any
      // day-based stat: three bad sessions on one day must count as a single
      // low day (#1338). This is the shared rule
      // PlanAdherenceRepository.meanAdherenceByDay, the same one
      // getConsecutiveLowAdherenceDays and the adherence summary use.
      final dayScores = PlanAdherenceRepository.meanAdherenceByDay(metrics);
      final totalDays = dayScores.length;
      final avgAdherence =
          dayScores.values.fold<double>(0.0, (sum, score) => sum + score) /
          totalDays;
      final lowDays = dayScores.values
          .where((score) => score < lowAdherenceThreshold)
          .length;

      final weeklyResult = await _weeklyForPlan(studentId, planId);
      if (weeklyResult.isFailure) {
        _logger.w(
          'getAdherenceReport failed to read weekly adherence for $studentId',
          weeklyResult.error,
        );
        return Result.failure(
          weeklyResult.error ?? 'Failed to read weekly adherence',
        );
      }
      final weekly = weeklyResult.data ?? [];
      final weeklyTrend = weekly.map((m) => m.adherenceScore).toList();

      return Result.success({
        'totalDays': totalDays,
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

      final todayResult = await _adherenceRepository.getByPlan(
        studentId,
        plan.planId,
      );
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

      if (plannedMinutes == 0 && plannedQuestions == 0)
        return Result.success(null);

      // Only dimensions with a positive target carry weight: an unplanned
      // dimension must not contribute a full 1.0 and mask low adherence
      // (#1599). With a single target the remaining dimension owns the whole
      // ratio; with both, keep the 60/40 minutes/questions split.
      final double overallRatio;
      if (plannedMinutes > 0 && plannedQuestions > 0) {
        overallRatio =
            (actualMinutes / plannedMinutes * 0.6 +
                    actualQuestions / plannedQuestions * 0.4)
                .clamp(0.0, 1.5)
                .toDouble();
      } else if (plannedMinutes > 0) {
        overallRatio = (actualMinutes / plannedMinutes)
            .clamp(0.0, 1.5)
            .toDouble();
      } else {
        overallRatio = (actualQuestions / plannedQuestions)
            .clamp(0.0, 1.5)
            .toDouble();
      }

      if (overallRatio < criticalAdherenceThreshold) {
        return Result.success(
          _l10n?.adherenceLowToday(actualMinutes, plannedMinutes) ??
              'You studied $actualMinutes min today vs $plannedMinutes min planned. '
                  'Consider redistributing the remaining workload.',
        );
      } else if (overallRatio < 0.7) {
        return Result.success(
          _l10n?.adherencePartialToday(actualMinutes, plannedMinutes) ??
              'You studied $actualMinutes min today vs $plannedMinutes min planned. '
                  'Try to catch up with the remaining topics.',
        );
      } else if (overallRatio > 1.2) {
        return Result.success(
          _l10n?.adherenceExceededToday(actualMinutes, plannedMinutes) ??
              'Great work! You studied $actualMinutes min vs $plannedMinutes min planned.',
        );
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
        _logger.w(
          '_calculateAdjustmentFactor failed to init adherence '
          'repository',
          initResult.error,
        );
        return Result.failure(
          initResult.error ?? 'Failed to init adherence repository',
        );
      }
      final planId = await _resolveActivePlanId(studentId);
      // Distinguish "no adherence data" from "zero adherence" (#2395): the
      // average alone is 0.0 for both, but a student with no records should
      // get a neutral factor while a student who actually scored 0 must get
      // the strongest cut. Scope the emptiness check exactly like the
      // average below (plan when one is active, student-wide otherwise).
      final recordsResult = planId != null
          ? await _adherenceRepository.getByPlan(studentId, planId)
          : await _adherenceRepository.getByStudent(studentId);
      if (recordsResult.isFailure) {
        _logger.w('_calculateAdjustmentFactor failed to read adherence '
            'records', recordsResult.error);
        return Result.failure(
            recordsResult.error ?? 'Failed to read adherence records');
      }
      if ((recordsResult.data ?? const []).isEmpty) {
        return Result.success(1.0);
      }
      final avgResult = await _averageForPlan(studentId, planId);
      if (avgResult.isFailure) {
        // Unknown adherence must not move targets: a failed read is not a
        // zero score (#521). Keep the plan unchanged (factor 1.0) instead
        // of collapsing to the 0.7 low-adherence floor.
        _logger.w(
          '_calculateAdjustmentFactor failed to read average adherence; '
          'keeping plan targets unchanged',
          avgResult.error,
        );
        return Result.success(1.0);
      }
      final avg = avgResult.data ?? 0.0;
      // Monotonic in adherence: 0.0 never yields a heavier plan than
      // 0.1 (both clamp to the 0.5 floor).
      return Result.success((avg + 0.3).clamp(0.5, 1.0));
    } catch (e) {
      _logger.w('_calculateAdjustmentFactor failed', e);
      return Result.failure(e.toString());
    }
  }
}
