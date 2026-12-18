import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

class PlanAdherenceRepository extends Repository<PlanAdherenceModel> {
  static final Logger _logger = const Logger('PlanAdherenceRepository');
  final Clock _clock;

  PlanAdherenceRepository({Clock? clock})
      : _clock = clock ?? SystemClock(),
        super(boxName: HiveBoxNames.planAdherence);

  /// Collapses per-session adherence records to one mean score per
  /// calendar day. Records are written per finished session, so a day can
  /// hold several: every day-based decision must aggregate them through
  /// this single rule instead of letting one record decide the whole day.
  static Map<DateTime, double> meanAdherenceByDay(
      Iterable<PlanAdherenceModel> records) {
    final totals = <DateTime, double>{};
    final counts = <DateTime, int>{};
    for (final record in records) {
      final day = record.date.dateOnly;
      totals[day] = (totals[day] ?? 0.0) + record.adherenceScore;
      counts[day] = (counts[day] ?? 0) + 1;
    }
    return {
      for (final day in totals.keys) day: totals[day]! / counts[day]!,
    };
  }

  /// Whether a day's mean adherence (see [meanAdherenceByDay]) reaches the
  /// shared [lowAdherenceThreshold]. A day without records is not completed.
  static bool isDayCompleted(double? dayScore) =>
      dayScore != null && dayScore >= lowAdherenceThreshold;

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

  /// Whether [m] belongs to [planId]. A null/empty [planId] means
  /// "student-wide" (legacy behaviour, used for export/backup), and
  /// legacy rows written before `planId` was recorded (null/empty on
  /// the row) are always included so they stay readable after a plan
  /// switch instead of silently vanishing from every scoped query.
  static bool matchesPlan(PlanAdherenceModel m, String? planId) {
    if (planId == null || planId.isEmpty) return true;
    final recordPlanId = m.planId;
    return recordPlanId == null ||
        recordPlanId.isEmpty ||
        recordPlanId == planId;
  }

  /// Student-wide records belonging to [planId] (plus legacy rows with
  /// no plan id — see [matchesPlan]). Implemented on top of the
  /// virtual [getByStudent] so hand-written fakes that only override
  /// that method keep working through the scoped read.
  Future<Result<List<PlanAdherenceModel>>> getByPlan(
      String studentId, String planId) async {
    try {
      final result = await getByStudent(studentId);
      if (result.isFailure) {
        _logger.w(
          'getByPlan failed to read adherence records for $studentId',
          result.error,
        );
        return Result.failure(
            result.error ?? 'Failed to read adherence records');
      }
      return Result.success(
        (result.data ?? [])
            .where((m) => matchesPlan(m, planId))
            .toList(),
      );
    } catch (e) {
      _logger.w('getByPlan failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<PlanAdherenceModel>>> getByDateRangeForPlan(
      String studentId, String planId, DateTime start, DateTime end) async {
    try {
      final result = await getByPlan(studentId, planId);
      if (result.isFailure) {
        _logger.w(
          'getByDateRangeForPlan failed to read adherence records '
          'for $studentId',
          result.error,
        );
        return Result.failure(
            result.error ?? 'Failed to read adherence records');
      }
      return Result.success(
        (result.data ?? [])
            .where((m) => !m.date.isBefore(start) && m.date.isBefore(end))
            .toList(),
      );
    } catch (e) {
      _logger.w('getByDateRangeForPlan failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<PlanAdherenceModel>>> getWeeklyForPlan(
      String studentId, String planId) async {
    // Same calendar-week window as [getWeekly] (#1148): a rolling 7×24h span
    // shifts by an hour across DST and disagrees with the digest and tracker.
    final now = _clock.now();
    return getByDateRangeForPlan(
        studentId, planId, startOfWeek(now), startOfNextWeek(now));
  }

  Future<Result<double>> getAverageAdherenceForPlan(
      String studentId, String planId) async {
    final metricsResult = await getByPlan(studentId, planId);
    if (metricsResult.isFailure) {
      // A failed read is not a zero score: propagate it so the card shows
      // an error state instead of a healthy-looking 0%.
      _logger.w(
        'getAverageAdherenceForPlan failed to read adherence records '
        'for $studentId',
        metricsResult.error,
      );
      return Result.failure(
          metricsResult.error ?? 'Failed to read adherence records');
    }
    final metrics = metricsResult.data ?? [];
    if (metrics.isEmpty) return Result.success(0.0);
    return Result.success(
        metrics.fold<double>(0.0, (sum, m) => sum + m.adherenceScore) /
            metrics.length);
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
      // A failed read is not a zero score: propagate it so callers can
      // surface the error instead of a healthy-looking 0%.
      _logger.w(
        'getAverageAdherence failed to read adherence records for $studentId',
        metricsResult.error,
      );
      return Result.failure(
          metricsResult.error ?? 'Failed to read adherence records');
    }
    final metrics = metricsResult.data ?? [];
    if (metrics.isEmpty) return Result.success(0.0);
    return Result.success(
        metrics.fold<double>(0.0, (sum, m) => sum + m.adherenceScore) /
            metrics.length);
  }

  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId,
      {double threshold = lowAdherenceThreshold}) async {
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
      return Result.success(_countConsecutiveLowDays(
          meanAdherenceByDay(metricsResult.data ?? []), threshold));
    } catch (e) {
      _logger.w(
          'getConsecutiveLowAdherenceDays failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  /// Plan-scoped variant of [getConsecutiveLowAdherenceDays]: only
  /// [planId]'s records (plus legacy rows with no plan id) feed the
  /// streak, so an abandoned plan's low days cannot shrink the active
  /// plan's targets.
  Future<Result<int>> getConsecutiveLowAdherenceDaysForPlan(
      String studentId, String planId,
      {double threshold = lowAdherenceThreshold}) async {
    try {
      final metricsResult = await getByPlan(studentId, planId);
      if (metricsResult.isFailure) {
        _logger.w(
          'getConsecutiveLowAdherenceDaysForPlan failed to read adherence '
          'records for $studentId',
          metricsResult.error,
        );
        return Result.failure(
            metricsResult.error ?? 'Failed to read adherence records');
      }
      return Result.success(_countConsecutiveLowDays(
          meanAdherenceByDay(metricsResult.data ?? []), threshold));
    } catch (e) {
      _logger.w(
          'getConsecutiveLowAdherenceDaysForPlan failed for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  int _countConsecutiveLowDays(
      Map<DateTime, double> dayScores, double threshold) {
    if (dayScores.isEmpty) return 0;

    // Walk back from today one calendar day at a time (construction,
    // not Duration arithmetic, so DST days step correctly). A good
    // day or a missing day breaks the chain, so stale records from
    // weeks ago never surface as a current streak. If today has no
    // record yet, yesterday's streak is still current; a latest
    // record older than yesterday is stale and counts as 0.
    var consecutive = 0;
    var expected = _clock.now().dateOnly;
    if (!dayScores.containsKey(expected)) {
      expected = DateTime(expected.year, expected.month, expected.day - 1);
    }
    while (true) {
      final score = dayScores[expected];
      if (score == null || score >= threshold) break;
      consecutive++;
      expected = DateTime(expected.year, expected.month, expected.day - 1);
    }
    return consecutive;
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
