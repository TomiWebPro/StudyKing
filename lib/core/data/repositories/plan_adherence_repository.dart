import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/adherence_day_aggregator.dart';
import 'package:studyking/core/utils/clock.dart';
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

      // Complete-day semantics live in the shared walk
      // (core/utils/study_streak.dart): today is still accumulating
      // sessions, so a low score today never extends the streak; a
      // today already at/above the threshold ends it. Collapsing
      // per-session rows to one mean score per day first keeps three
      // bad sessions on one day counting as a single low day.
      // Rest-day records are dropped for the same reason a rest day is
      // neutral in the streak walk (#520/#3372).
      final dayScores = meanScoreByDay(metrics
          .where((m) => !rest.contains(m.date.dateOnly))
          .map((m) => (date: m.date, score: m.adherenceScore)));
      final streakDays = lowAdherenceStreakDays(dayScores, _clock.now(),
          threshold: threshold, restDays: rest);
      return Result.success(streakDays.length);
    } catch (e) {
      _logger.w(
          'getConsecutiveLowAdherenceDays failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<PlanAdherenceModel?>> getToday(String studentId) async {
    return Result.capture(() async {
      final today = _clock.now();
      final startOfDay = today.dateOnly;
      // Calendar-day bound: DST-transition days are 23h/25h long, so a fixed
      // 24h span (`startOfDay.add(Timeouts.day)`) is not the next local midnight.
      final endOfDay = DateTime(startOfDay.year, startOfDay.month, startOfDay.day + 1);
      final todayMetrics = filterBy((m) => m.studentId, studentId).where(
          (m) => !m.date.isBefore(startOfDay) && m.date.isBefore(endOfDay));
      return todayMetrics.isNotEmpty ? todayMetrics.first : null;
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
