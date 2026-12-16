import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

class PlanAdherenceRepository extends Repository<PlanAdherenceModel> {
  static final Logger _logger = const Logger('PlanAdherenceRepository');

  /// Minimum mean adherence score for a calendar day to count as
  /// completed. Every day-based adherence decision must use this single
  /// constant instead of repeating the literal.
  static const double completionThreshold = 0.5;

  final Clock _clock;

  PlanAdherenceRepository({Clock? clock})
      : _clock = clock ?? SystemClock(),
        super(boxName: HiveBoxNames.planAdherence);

  /// Collapses per-session adherence records to one mean score per
  /// calendar day. Records are written per finished session, so a day can
  /// hold several: day-based decisions must aggregate them instead of
  /// letting a single record decide the whole day.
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

  /// Whether a day's mean adherence (see [meanAdherenceByDay]) reaches
  /// [completionThreshold]. A day without records is not completed.
  static bool isDayCompleted(double? dayScore) =>
      dayScore != null && dayScore >= completionThreshold;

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
      return byStudent
          .where((m) => m.date.isAfter(start) && m.date.isBefore(end))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    }, context: 'getByDateRange');
  }

  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async {
    final now = DateTime.now();
    final weekAgo = now.subtract(Timeouts.week);
    return getByDateRange(studentId, weekAgo, now);
  }

  Future<Result<double>> getAverageAdherence(String studentId) async {
    return Result.capture(() async {
      final metricsResult = await getByStudent(studentId);
      if (metricsResult.isFailure) return 0.0;
      final metrics = metricsResult.data!;
      if (metrics.isEmpty) return 0.0;
      return metrics.fold<double>(0.0, (sum, m) => sum + m.adherenceScore) /
          metrics.length;
    }, context: 'getAverageAdherence');
  }

  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId,
      {double threshold = completionThreshold}) async {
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

      // Adherence records are written per finished session (several per
      // day), so collapse to one mean score per calendar day first
      // (shared rule in [meanAdherenceByDay]): three bad sessions on one
      // day must count as a single low day.
      final dayScores = meanAdherenceByDay(metrics);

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
    try {
      final metrics = filterBy((m) => m.studentId, studentId);
      for (final m in metrics) {
        final result = await super.delete(m.id);
        if (result.isFailure) {
          _logger.w('Failed to delete plan adherence ${m.id}', result.error);
          return result;
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w(
          'Failed to delete plan adherence records for $studentId', e);
      return Result.failure(e.toString());
    }
  }
}
