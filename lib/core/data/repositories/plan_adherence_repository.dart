import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/adherence_day_aggregator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

class PlanAdherenceRepository extends Repository<PlanAdherenceModel> {
  static final Logger _logger = const Logger('PlanAdherenceRepository');
  final Clock _clock;

  PlanAdherenceRepository({Clock? clock})
      : _clock = clock ?? SystemClock(),
        super(boxName: HiveBoxNames.planAdherence);

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.planAdherence);
    }, context: 'init');
  }

  Future<Result<void>> create(PlanAdherenceModel model) async {
    // Repository.save reports write failures as Result.failure (it does not
    // throw), so the result must be propagated — discarding it here would
    // mask a failed adherence write as success.
    final result = await super.save(model.id, model);
    if (result.isFailure) {
      _logger.w('Failed to persist plan adherence ${model.id}', result.error);
    }
    return result;
  }

  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    return Result.capture(() async {
      final results = filterBy((m) => m.studentId, studentId)
        ..sort((a, b) => b.date.compareTo(a.date));
      return results;
    }, context: 'getByStudent');
  }

  Future<Result<List<PlanAdherenceModel>>> getByDateRange(
      String studentId, DateTime start, DateTime end) async {
    return Result.capture(() async {
      final byStudent = filterBy((m) => m.studentId, studentId);
      // Half-open [start, end): an inclusive start keeps a record exactly on
      // the window's first midnight, and an exclusive end keeps consecutive
      // windows disjoint.
      return byStudent
          .where((m) => !m.date.isBefore(start) && m.date.isBefore(end))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    }, context: 'getByDateRange');
  }

  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async {
    // The same calendar-week window as the digest and the tracker: a rolling
    // 7×24h span shifts by an hour across DST and disagrees with them
    // (#1148). Half-open [start, next start) so a record exactly at Monday
    // midnight belongs to exactly one week.
    final now = _clock.now();
    return getByDateRange(studentId, startOfWeek(now), startOfNextWeek(now));
  }

  Future<Result<double>> getAverageAdherence(String studentId) async {
    final metricsResult = await getByStudent(studentId);
    if (metricsResult.isFailure) {
      // A failed read is unknown adherence, not zero: masking it as 0.0
      // silently cuts plan targets (the adjustment factor mapped 0 to
      // 0.7). Propagate it so callers decide (#521).
      _logger.w(
        'getAverageAdherence failed to read adherence records for '
        '$studentId',
        metricsResult.error,
      );
      return Result.failure(
          metricsResult.error ?? 'Failed to read adherence records');
    }
    final metrics = metricsResult.data ?? const <PlanAdherenceModel>[];
    return Result.capture(() async {
      // One mean per calendar day before averaging (#521): raw-row means
      // let a day with three sessions weigh three times a day with one.
      final aggregator = AdherenceDayAggregator(clock: _clock);
      final days = aggregator.aggregate(
        sessions: metrics.map(
          (m) => AdherenceSession(
            date: m.date,
            score: m.adherenceScore,
            plannedQuestions: m.plannedQuestions,
            actualQuestions: m.actualQuestions,
            plannedMinutes: m.plannedMinutes,
            actualMinutes: m.actualMinutes,
          ),
        ),
      );
      return aggregator.averageScore(days);
    }, context: 'getAverageAdherence');
  }

  /// Consecutive low-adherence days ending today (or yesterday).
  ///
  /// [restDays] are the plan's rest days: they are neutral for the run
  /// (#520/#3372) - a rest day without a record neither breaks it nor is
  /// counted, and a record written on one is ignored. The caller owns the
  /// plan read; without it the walk is rest-unaware.
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId,
      {double threshold = lowAdherenceThreshold,
      Set<DateTime> restDays = const {}}) async {
    try {
      final metricsResult = await getByStudent(studentId);
      if (metricsResult.isFailure) {
        _logger.w(
          'getConsecutiveLowAdherenceDays failed to read adherence '
          'records for $studentId',
          metricsResult.error,
        );
        return Result.failure(
            metricsResult.error ?? 'Failed to read adherence records');
      }
      final metrics = metricsResult.data ?? [];
      if (metrics.isEmpty) return Result.success(0);
      final rest = restDays.map((d) => d.dateOnly).toSet();

      // Adherence records are written per finished session (several per
      // day), so collapse to one mean score per calendar day with the
      // canonical aggregator (#521) - the same definition as
      // [getAverageAdherence], never a second counting rule. Rest-day
      // records are dropped for the same reason a rest day is neutral in
      // the streak walk (#520/#3372).
      final aggregator = AdherenceDayAggregator(clock: _clock);
      final days = aggregator.aggregate(
        sessions: metrics.map(
          (m) => AdherenceSession(date: m.date, score: m.adherenceScore),
        ),
        planDays:
            rest.map((day) => AdherencePlanDay(date: day, isRestDay: true)),
      );
      final dayScores = <DateTime, double>{
        for (final day in days)
          if (!day.isRestDay) day.date: day.score,
      };

      // Canonical streak semantics (#351): a low day qualifies when
      // its mean score is below [threshold]; the today-or-yesterday
      // anchor and calendar-day stepping come from study_streak.dart.
      // Every recorded day is an evaluated day, so a good record
      // today breaks the low streak instead of falling back to
      // yesterday. A missing day breaks the chain, so stale records
      // from weeks ago never surface as a current streak.
      final lowDays = dayScores.entries
          .where((e) => e.value < threshold)
          .map((e) => e.key)
          .toSet();
      return Result.success(currentStreakLength(
        lowDays,
        _clock.now(),
        evaluatedDays: dayScores.keys.toSet(),
        restDays: rest,
      ));
    } catch (e) {
      _logger.w(
          'getConsecutiveLowAdherenceDays failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  /// Returns the latest adherence row for today, or null when the
  /// student has no row today. Several rows are written per day (one
  /// per finished session, #2823), so "today" is defined as the row
  /// with the greatest [PlanAdherenceModel.date] - never the first row
  /// in box (insertion) order, which would resurface the morning row
  /// after later sessions. [newestBy] is the one shared rule for that.
  Future<Result<PlanAdherenceModel?>> getToday(String studentId) async {
    return Result.capture(() async {
      final today = _clock.now();
      final startOfDay = today.dateOnly;
      // Calendar-day bound: DST-transition days are 23h/25h long, so a fixed
      // 24h span (`startOfDay.add(Timeouts.day)`) is not the next local midnight.
      final endOfDay = DateTime(startOfDay.year, startOfDay.month, startOfDay.day + 1);
      final todayMetrics = filterBy((m) => m.studentId, studentId).where(
          (m) => !m.date.isBefore(startOfDay) && m.date.isBefore(endOfDay));
      return newestBy(todayMetrics, at: (m) => m.date);
    }, context: 'getToday');
  }

  Future<Result<void>> deleteByStudent(String studentId) async {
    List<PlanAdherenceModel> metrics = const [];
    try {
      metrics = filterBy((m) => m.studentId, studentId);
      if (metrics.isEmpty) return Result.success(null);
      // One box transaction: Hive commits every frame or none, so a
      // failure cannot leave half the student's history erased.
      await box.deleteAll(metrics.map((m) => m.id));
      return Result.success(null);
    } catch (e) {
      // Defensive rollback for boxes that apply part of a batch before
      // throwing: put the records we know about back.
      for (final metric in metrics) {
        final restore = await put(metric.id, metric);
        if (restore.isFailure) {
          _logger.w(
            'Failed to restore plan adherence ${metric.id} after a '
            'failed batch delete',
            restore.error,
          );
        }
      }
      _logger.w(
          'Failed to delete plan adherence records for $studentId', e);
      return Result.failure(e.toString());
    }
  }
}
