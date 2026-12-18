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
    return Result.capture(() async {
      final metricsResult = await getByStudent(studentId);
      if (metricsResult.isFailure) return 0.0;
      // Off-plan rows (see PlanAdherenceModel.isOffPlan) carry no adherence:
      // counting them would average in days the plan never covered.
      final metrics = metricsResult.data!.where((m) => m.countsTowardAdherence).toList();
      if (metrics.isEmpty) return 0.0;
      return metrics.fold<double>(0.0, (sum, m) => sum + m.adherenceScore) /
          metrics.length;
    }, context: 'getAverageAdherence');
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
      // Off-plan rows carry no adherence and must neither extend nor break
      // the low-adherence chain: they are simply not part of it.
      final metrics = (metricsResult.data ?? []).where((m) => m.countsTowardAdherence).toList();
      if (metrics.isEmpty) return Result.success(0);

      // Adherence records are written per finished session (several per
      // day), so collapse to one mean score per calendar day first:
      // three bad sessions on one day must count as a single low day.
      final dayTotals = <DateTime, double>{};
      final dayCounts = <DateTime, int>{};
      for (final metric in metrics) {
        final day = metric.date.dateOnly;
        dayTotals[day] = (dayTotals[day] ?? 0.0) + metric.adherenceScore;
        dayCounts[day] = (dayCounts[day] ?? 0) + 1;
      }
      final dayScores = <DateTime, double>{
        for (final day in dayTotals.keys)
          day: dayTotals[day]! / dayCounts[day]!,
      };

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
      return Result.success(consecutive);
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
