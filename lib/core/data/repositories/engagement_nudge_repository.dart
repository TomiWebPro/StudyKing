import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';

class EngagementNudgeRepository extends Repository<EngagementNudgeModel> {
  static final Logger _logger = const Logger('EngagementNudgeRepository');

  /// Maximum nudges persisted per student per calendar day (#1866). This
  /// repository is the single write path for every nudge writer (mentor
  /// wellbeing checks, engagement scheduler, settings "check now"), so
  /// enforcing the cap here makes all of them share one budget instead of
  /// each checking a stale count once per run and overshooting.
  static const int maxPerStudentPerDay = 5;

  EngagementNudgeRepository({Clock? clock})
      : _clock = clock ?? SystemClock(),
        super(boxName: HiveBoxNames.engagementNudges);

  final Clock _clock;

  /// Serialises [create] calls on this repository instance: the cap check
  /// and the write are not atomic, so two overlapping writers (mentor chat
  /// turn, engagement scheduler, settings "check now") could both read four
  /// rows and each write one more. Chaining every create behind the previous
  /// one makes check-then-put atomic within the process; the chain is kept
  /// alive after a failure so one failed write never blocks later ones.
  Future<void> _writeQueue = Future<void>.value();

  Future<void> init() async {
    await openBox(HiveBoxNames.engagementNudges);
  }

  /// Canonical idempotency key for one calendar day (#1865): the same
  /// (student, type, cause, discriminator) nudge must be recorded at most
  /// once per day no matter how often a check re-runs. The cause is the
  /// leading segment of the caller-minted id (`overwork_…`, `wellbeing_…`
  /// for late-night, `revision_…`, `streak_…`, `inactive_…`, `plan_…`,
  /// `missed_…`, `adp_…`), which distinguishes distinct causes that share
  /// a [EngagementNudgeModel.nudgeType]; topic/day-count discriminators
  /// keep legitimately distinct same-type nudges (e.g. revision per topic)
  /// apart.
  static String _dedupeKey(EngagementNudgeModel nudge) {
    final day = nudge.sentAt.dateOnly;
    final cause = nudge.id.split('_').first;
    return '${nudge.studentId}|${nudge.nudgeType}|'
        '${day.year}-${day.month}-${day.day}|$cause|'
        '${nudge.topicId ?? ''}|${nudge.dayCount ?? ''}';
  }

  /// Persists [nudge] unless an identical nudge was already recorded
  /// today or the student's daily budget is already spent. Both cases
  /// return a failure (callers already treat a failed create as "not
  /// persisted": no message/notification is shown), so a repeat check in
  /// the same day is a no-op instead of a duplicate record that also
  /// re-fires its notification.
  ///
  /// Calls are serialised through [_writeQueue] so the cap check and the
  /// write behave atomically even when several writers overlap.
  Future<Result<void>> create(EngagementNudgeModel nudge) {
    final task = _writeQueue.then((_) => _createSerialized(nudge));
    // Swallow the outcome for the queue only: the caller still receives it
    // through [task] (a failed task must not break the chain).
    _writeQueue = task.then<void>((_) {}, onError: (_) {});
    return task;
  }

  Future<Result<void>> _createSerialized(EngagementNudgeModel nudge) async {
    try {
      // Anchor the per-day window on the nudge's own timestamp: the dedupe
      // key and the cap both describe the day this nudge belongs to, even
      // when a scheduler with an injected clock creates it for another day.
      final todaysForStudent = filterBy((n) => n.studentId, nudge.studentId)
          .where((n) => isInCalendarDay(n.sentAt, nudge.sentAt))
          .toList();
      final key = _dedupeKey(nudge);
      final isDuplicate = todaysForStudent.any(
        (existing) => existing.id == nudge.id || _dedupeKey(existing) == key,
      );
      if (isDuplicate) {
        _logger.w(
          'Skipping duplicate nudge ${nudge.id} for student '
          '${nudge.studentId}: an identical nudge was already recorded '
          'on ${nudge.sentAt.dateOnly}',
        );
        return Result.failure(
          'Duplicate nudge for student ${nudge.studentId} on '
          '${nudge.sentAt.dateOnly}: already recorded today',
        );
      }
      if (todaysForStudent.length >= maxPerStudentPerDay) {
        _logger.w(
          'Skipping nudge ${nudge.id} for student ${nudge.studentId}: '
          'daily cap of $maxPerStudentPerDay nudges already reached',
        );
        return Result.failure(
          'Daily nudge cap of $maxPerStudentPerDay already reached for '
          'student ${nudge.studentId}',
        );
      }
      return await super.put(nudge.id, nudge);
    } catch (e) {
      _logger.w('Failed to create nudge ${nudge.id}', e);
      return Result.failure('Failed to create nudge: $e');
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getByStudent(
      String studentId) async {
    return Result.capture(() async {
      final all = filterBy((n) => n.studentId, studentId)
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
      return all;
    }, context: 'getByStudent');
  }

  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(
      String studentId, {int limit = 10}) async {
    try {
      final allResult = await getByStudent(studentId);
      if (allResult.isFailure) {
        return Result.failure(allResult.error);
      }
      return Result.success(allResult.data!.take(limit).toList());
    } catch (e) {
      _logger.w(e.toString(), e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(
      String studentId) async {
    return Result.capture(() async {
      final byStudent = filterBy((n) => n.studentId, studentId);
      return byStudent.where((n) => !n.wasActedUpon).toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    }, context: 'getUnactedByStudent');
  }

  Future<Result<void>> markActedUpon(String id) async {
    try {
      final nudge = box.get(id);
      if (nudge == null) {
        return Result.success(null);
      }
      final result = await super.put(
          id, nudge.copyWith(wasActedUpon: true, actedUponAt: DateTime.now()));
      if (result.isFailure) {
        _logger.w('Failed to mark nudge $id acted upon', result.error);
      }
      return result;
    } catch (e) {
      _logger.w('markActedUpon failed for nudge $id: $e', e);
      return Result.failure('markActedUpon failed: $e');
    }
  }

  Future<Result<int>> getTodayCount(String studentId) async {
    return Result.capture(() async {
      final now = _clock.now();
      return filterBy((n) => n.studentId, studentId)
          .where((n) => isInCalendarDay(n.sentAt, now))
          .length;
    }, context: 'getTodayCount');
  }

  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.capture(() async {
      final byStudent = filterBy((n) => n.studentId, studentId);
      return byStudent.where((n) => n.nudgeType == nudgeType).toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    }, context: 'getByType');
  }

  Future<Result<void>> deleteOld(int daysOld) async {
    try {
      final cutoff = DateTime.now().subtract(Duration(days: daysOld));
      final old = box.values.where((n) => n.sentAt.isBefore(cutoff)).toList();
      for (final n in old) {
        final result = await super.delete(n.id);
        if (result.isFailure) {
          _logger.w('Failed to delete old nudge ${n.id}', result.error);
          return result;
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('deleteOld failed: $e', e);
      return Result.failure('deleteOld failed: $e');
    }
  }
}
