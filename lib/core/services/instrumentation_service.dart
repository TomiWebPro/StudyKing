import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/storage_key.dart';
import 'package:studyking/core/utils/id_generator.dart';
import '../errors/result.dart';
import '../utils/study_utils.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import '../utils/logger.dart';
import '../utils/secret_redaction.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import '../data/hive_box_names.dart';
import 'package:hive_flutter/hive_flutter.dart';

class MasteryImprovementTracker {
  static final Logger _logger = const Logger('MasteryImprovementTracker');

  final Map<String, MasteryState> _previousStates = {};
  List<MasteryImprovementMetric> _metrics = [];
  late Box _box;
  bool _initialized = false;

  /// Optional box override for tests (e.g. a box whose writes throw);
  /// production uses the Hive box opened in [init].
  MasteryImprovementTracker({Box<dynamic>? box}) : _injectedBox = box;
  final Box<dynamic>? _injectedBox;

  /// (Re)loads metrics from the Hive box.
  ///
  /// Idempotent but reloadable: a second call re-reads the box instead of
  /// returning early, so metrics recorded through a different
  /// [InstrumentationService] instance (e.g. the session tracker) become
  /// visible to a long-lived dashboard instance after a refresh.
  Future<void> init() async {
    _box = _injectedBox ??
        await HiveInitializer.box<MasteryImprovementMetric>(
            HiveBoxNames.masteryImprovementMetrics);
    _initialized = true;
    _reloadFromBox();
  }

  /// Replaces the in-memory metrics with the box contents.
  ///
  /// Replacement (not append) keeps refreshes duplicate-free, and the
  /// box-open guard keeps reads safe before [init] or after the box was
  /// closed (e.g. in tests), falling back to the in-memory list.
  void _reloadFromBox() {
    if (!_initialized) return;
    try {
      if (!Hive.isBoxOpen(HiveBoxNames.masteryImprovementMetrics)) return;
      _metrics = _box.values.cast<MasteryImprovementMetric>().toList();
    } catch (e) {
      _logger.w('Failed to reload mastery improvement metrics', e);
    }
  }

  Future<Result<void>> trackImprovement({
    required MasteryState currentState,
    required String studentId,
  }) async {
    final key = buildStorageKey([studentId, currentState.topicId]);
    final previousState = _previousStates[key];

    if (previousState != null && previousState.accuracy != currentState.accuracy) {
      final metric = MasteryImprovementMetric(
        date: DateTime.now(),
        studentId: studentId,
        topicId: currentState.topicId,
        previousAccuracy: previousState.accuracy,
        currentAccuracy: currentState.accuracy,
        accuracyDelta: currentState.accuracy - previousState.accuracy,
        previousMasteryLevel: previousState.readinessScore,
        currentMasteryLevel: currentState.readinessScore,
        previousLevel: previousState.masteryLevel,
        currentLevel: currentState.masteryLevel,
      );
      try {
        await _box.add(metric);
        _metrics.add(metric);
      } catch (e, st) {
        _logger.w(
            'Failed to persist mastery improvement metric for $studentId/${currentState.topicId}',
            e,
            st);
        _previousStates[key] = currentState;
        return Result.failure(e.toString());
      }
    }

    _previousStates[key] = currentState;
    return Result.success(null);
  }

  List<MasteryImprovementMetric> getImprovements(String studentId) {
    _reloadFromBox();
    return _metrics.where((m) => m.studentId == studentId).toList();
  }

  List<MasteryImprovementMetric> getRecentImprovements(String studentId, {int days = 7}) {
    _reloadFromBox();
    final cutoff = DateTime.now().subtract(Duration(days: days));
    return _metrics.where((m) =>
        m.studentId == studentId &&
        m.date.isAfter(cutoff)
    ).toList();
  }

  /// Count of level-ups for [studentId]. When [days] is given, only
  /// metrics from the last [days] days count (same cutoff as
  /// [getRecentImprovements]); when omitted, the count is all-time.
  int getLevelUpCount(String studentId, {int? days}) {
    _reloadFromBox();
    final metrics = days == null
        ? _metrics
        : getRecentImprovements(studentId, days: days);
    return metrics.where((m) => m.studentId == studentId && m.leveledUp).length;
  }

  double getAverageImprovement(String studentId) {
    _reloadFromBox();
    final studentMetrics = _metrics.where((m) => m.studentId == studentId).toList();
    if (studentMetrics.isEmpty) return 0.0;
    return studentMetrics.map((m) => m.accuracyDelta).reduce((a, b) => a + b) / studentMetrics.length;
  }

  MasteryState? getPreviousState(String studentId, String topicId) {
    return _previousStates[buildStorageKey([studentId, topicId])];
  }
}

class InstrumentationService {
  static final Logger _logger = const Logger('InstrumentationService');
  final MasteryGraphRepository _repository;
  final MasteryImprovementTracker _improvementTracker;
  final PlanAdherenceRepository? _adherenceRepository;

  InstrumentationService({
    MasteryGraphRepository? repository,
    PlanAdherenceRepository? adherenceRepository,
    MasteryImprovementTracker? improvementTracker,
  })  : _repository = repository ?? MasteryGraphRepository(),
        _adherenceRepository = adherenceRepository,
        _improvementTracker = improvementTracker ?? MasteryImprovementTracker();

  Future<void> init() async {
    await _repository.init();
    await _adherenceRepository?.init();
    await _improvementTracker.init();
  }

  Future<Result<void>> recordPlanAdherence({
    required String studentId,
    required int plannedQuestions,
    required int actualQuestions,
    required int plannedMinutes,
    required int actualMinutes,
    DateTime? date,
  }) async {
    try {
      final recordDate = date ?? DateTime.now();
      final score = calculateAdherenceScore(
        plannedQuestions: plannedQuestions,
        actualQuestions: actualQuestions,
        plannedMinutes: plannedMinutes,
        actualMinutes: actualMinutes,
      );
      final model = PlanAdherenceModel(
        id: IdGenerator.generate('adh'),
        studentId: studentId,
        date: recordDate,
        plannedQuestions: plannedQuestions,
        actualQuestions: actualQuestions,
        plannedMinutes: plannedMinutes,
        actualMinutes: actualMinutes,
        adherenceScore: score ?? 0.0,
        // No planned workload is a not-applicable day, not a perfect one.
        isOffPlan: score == null,
        // This path records a finished session that counted both answered
        // questions and minutes, so both dimensions are observed - state it
        // instead of leaving the row ambiguous (#1938).
        reportedDimensions: AdherenceDimension.values.toSet(),
      );
      final adherenceRepository = _adherenceRepository;
      if (adherenceRepository == null) {
        _logger.w('Adherence repository not initialized for ${redactIdentifier(studentId)}');
        return Result.failure('Adherence repository not initialized');
      }
      final createResult = await adherenceRepository.create(model);
      if (createResult.isFailure) {
        _logger.w(
            'Failed to persist plan adherence for $studentId', createResult.error);
        return Result.failure(createResult.error, errorKind: createResult.errorKind);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to record plan adherence for $studentId', e);
      return Result.failure(e.toString());
    }
  }


  Future<Result<void>> trackMasteryImprovement(String studentId, String topicId) async {
    final result = await _repository.getMasteryState(studentId, topicId);
    if (result.isFailure) {
      return Result.failure(result.error);
    }

    final trackResult = await _improvementTracker.trackImprovement(
      currentState: result.data!,
      studentId: studentId,
    );
    if (trackResult.isFailure) {
      _logger.w(
          'trackMasteryImprovement failed to persist metric for $studentId/$topicId',
          trackResult.error);
      return Result.failure(trackResult.error);
    }

    return Result.success(null);
  }

  Future<Result<Map<String, dynamic>>> getInstrumentationDashboard(String studentId) async {
    try {
      double avgAdherence = 0.0;
      int weeklyMetricsCount = 0;
      double weeklyAdherenceAvg = 0.0;
      int consecutiveLowDays = 0;

      if (_adherenceRepository != null) {
        final avgResult = await _adherenceRepository.getAverageAdherence(studentId);
        if (avgResult.isFailure) {
          _logger.w('getAverageAdherence failed for $studentId: ${avgResult.error}');
        }
        avgAdherence = avgResult.data ?? 0.0;
        final weeklyResult = await _adherenceRepository.getWeekly(studentId);
        if (weeklyResult.isFailure) {
          _logger.w('getWeekly failed for $studentId: ${weeklyResult.error}');
        }
        final weeklyMetrics = (weeklyResult.data ?? []).where((m) => m.countsTowardAdherence).toList();
        weeklyMetricsCount = weeklyMetrics.length;
        weeklyAdherenceAvg = weeklyMetrics.isEmpty
            ? 0.0
            : weeklyMetrics.fold<double>(0.0, (sum, m) => sum + m.adherenceScore) / weeklyMetrics.length;
        final lowDaysResult = await _adherenceRepository.getConsecutiveLowAdherenceDays(studentId);
        if (lowDaysResult.isFailure) {
          _logger.w('getConsecutiveLowAdherenceDays failed for $studentId: ${lowDaysResult.error}');
        }
        consecutiveLowDays = lowDaysResult.data ?? 0;
      }

      final improvements = _improvementTracker.getRecentImprovements(studentId, days: 7);
      // 'levelUpsThisWeek' must be a 7-day count, not the all-time total (#1121).
      final levelUps = _improvementTracker.getLevelUpCount(studentId, days: 7);
      final avgImprovement = _improvementTracker.getAverageImprovement(studentId);

      final snapshotResult = await _repository.getMasterySnapshot(studentId);
      if (snapshotResult.isFailure) {
        // A failed snapshot must not be reported as real zeros: the mastery
        // figures would be indistinguishable from a student with no data,
        // and every downstream mentor/dashboard decision would trust them
        // (#1494, architect direction on failure-as-empty).
        _logger.w(
            'getMasterySnapshot failed for ${redactIdentifier(studentId)}', snapshotResult.error);
        return Result.failure(snapshotResult.error, errorKind: snapshotResult.errorKind);
      }
      final snapshot = snapshotResult.data!;

      return Result.success({
        'planAdherence': {
          'averageAdherence': avgAdherence,
          'weeklyMetricsCount': weeklyMetricsCount,
          'weeklyAdherenceAvg': weeklyAdherenceAvg,
          'consecutiveLowDays': consecutiveLowDays,
        },
        'masteryImprovement': {
          'recentImprovementsCount': improvements.length,
          'levelUpsThisWeek': levelUps,
          'averageAccuracyDelta': avgImprovement,
          'totalTopicsTracked': snapshot['totalTopics'],
          'masteredTopics': snapshot['masteredTopics'],
        },
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      _logger.w('getInstrumentationDashboard failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<PlanAdherenceModel>>> getAdherenceHistory(String studentId) async {
    if (_adherenceRepository == null) return Result.failure('AdherenceRepository not available');
    final result = await _adherenceRepository.getByStudent(studentId);
    if (result.isFailure) {
      _logger.w('getAdherenceHistory failed for $studentId: ${result.error}');
      return Result.failure(result.error);
    }
    return result;
  }

  Result<List<MasteryImprovementMetric>> getImprovementHistory(String studentId) {
    try {
      return Result.success(_improvementTracker.getImprovements(studentId));
    } catch (e) {
      _logger.w('getImprovementHistory failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  /// Builds the instrumentation export payload.
  ///
  /// Truthful by contract (#596): the caller receives the data that was
  /// built, and a section that cannot be read is a failure - never a
  /// log-only success with an empty section.
  Future<Result<Map<String, dynamic>>> exportInstrumentationData(String studentId) async {
    try {
      final improvementsResult = getImprovementHistory(studentId);
      if (improvementsResult.isFailure) {
        _logger.w('exportInstrumentationData: improvement history failed for ${redactIdentifier(studentId)}: ${improvementsResult.error}');
        return Result.failure(improvementsResult.error);
      }
      final improvements = improvementsResult.data!;

      if (_adherenceRepository == null) {
        _logger.w('exportInstrumentationData: adherence repository not available for ${redactIdentifier(studentId)}');
        return Result.failure('AdherenceRepository not available');
      }
      final modelsResult = await _adherenceRepository.getByStudent(studentId);
      if (modelsResult.isFailure) {
        _logger.w('exportInstrumentationData failed to load adherence for ${redactIdentifier(studentId)}: ${modelsResult.error}');
        return Result.failure(modelsResult.error);
      }
      final adherenceData = modelsResult.data!.map((m) => m.toJson()).toList();

      final data = <String, dynamic>{
        'studentId': studentId,
        'exportedAt': formatExportTimestamp(DateTime.now()),
        'adherenceMetrics': adherenceData,
        'improvementMetrics': improvements.map((m) => m.toJson()).toList(),
      };

      _logger.d('Instrumentation data prepared: ${data.keys.length} categories');
      return Result.success(data);
    } catch (e) {
      _logger.w('exportInstrumentationData failed for ${redactIdentifier(studentId)}', e);
      return Result.failure(e.toString());
    }
  }
}
