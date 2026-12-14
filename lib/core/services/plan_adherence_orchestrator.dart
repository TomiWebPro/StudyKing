import '../errors/result.dart';
import '../utils/logger.dart';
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
  final bool requiresRegeneration;
  final bool requiresEscalation;
  final String message;

  const AdherenceDeviation({
    this.consecutiveLowDays = 0,
    this.averageAdherence = 1.0,
    this.requiresRegeneration = false,
    this.requiresEscalation = false,
    this.message = '',
  });
}

class AbsenceDeviation extends AdherenceDeviation {
  final int daysSinceLastActivity;

  const AbsenceDeviation({
    this.daysSinceLastActivity = 0,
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

      AdherenceDeviation result;
      if (lowDays >= 7) {
        result = AdherenceDeviation(
          consecutiveLowDays: lowDays,
          averageAdherence: avgAdherence,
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

      final adjustedConfig = PlanGenerationConfig(
        planDurationDays: existingPlan?.planDurationDays ?? 7,
        targetMinutesPerDay: (existingPlan?.targetMinutesPerDay ?? 30.0) * adjustedFactor,
        targetQuestionsPerDay: ((existingPlan?.targetQuestionsPerDay ?? 15) * adjustedFactor).round().clamp(5, 50),
        masteryThreshold: 0.8,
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
      final lowDays = metrics.where((m) => m.adherenceScore < 0.5).length;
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

      final minRatio = plannedMinutes > 0
          ? actualMinutes / plannedMinutes
          : 1.0;
      final qRatio = plannedQuestions > 0
          ? actualQuestions / plannedQuestions
          : 1.0;
      final overallRatio = (minRatio * 0.6 + qRatio * 0.4).clamp(0.0, 1.5);

      if (overallRatio < 0.3) {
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
