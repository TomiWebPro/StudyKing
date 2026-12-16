import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';

class SessionRepository extends Repository<Session> {
  static final Logger _logger = const Logger('SessionRepository');
  final Clock _clock;

  SessionRepository({Clock? clock}) : _clock = clock ?? SystemClock(), super(boxName: HiveBoxNames.sessionsTyped);

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.sessionsTyped);
    }, context: 'SessionRepository.init');
  }

  @override
  Future<Result<void>> save(String key, Session item) async {
    return super.put(key, item);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.capture(() async {
      final sessions = box.values.toList();
      sessions.sort((a, b) => b.startTime.compareTo(a.startTime));
      return sessions;
    }, context: 'getAll');
  }

  Future<Result<List<Session>>> getByDate(DateTime date) async {
    return Result.capture(() async {
      return _sessionsOnDay(box.values, date);
    }, context: 'getByDate');
  }

  /// Canonical student-scoped day query: student identity is an explicit
  /// parameter, never ambient state, so a caller can never accidentally fold
  /// another student's sessions into this student's stats.
  Future<Result<List<Session>>> getByStudentAndDate(
      String studentId, DateTime date) async {
    return Result.capture(() async {
      return _sessionsOnDay(
        box.values.where((s) => s.studentId == studentId),
        date,
      );
    }, context: 'getByStudentAndDate');
  }

  List<Session> _sessionsOnDay(Iterable<Session> sessions, DateTime date) {
    final start = date.dateOnly;
    // Calendar-day bound: DST-transition days are 23h/25h long, so a fixed
    // 24h span (`start.add(Timeouts.day)`) is not the next local midnight.
    final end = DateTime(start.year, start.month, start.day + 1);
    return sessions
        .where((s) =>
            !s.startTime.isBefore(start) && s.startTime.isBefore(end))
        .toList();
  }

  Future<Result<List<Session>>> getByType(SessionType type) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.type == type).toList();
    }, context: 'getByType');
  }

  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.studentId == studentId).toList();
    }, context: 'getByStudent');
  }

  Future<Result<List<Session>>> getBySubject(String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.subjectId == subjectId).toList();
    }, context: 'getBySubject');
  }

  Future<Result<List<Session>>> getByStudentAndSubject(
      String studentId, String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all
          .where((s) => s.studentId == studentId && s.subjectId == subjectId)
          .toList();
    }, context: 'getByStudentAndSubject');
  }

  Future<Result<List<Session>>> getRecentSessionsForSubject(String subjectId,
      {int limit = 10}) async {
    return Result.capture(() async {
      final all = box.values.toList();
      final filtered = all.where((s) => s.subjectId == subjectId).toList();
      filtered.sort((a, b) =>
          b.startTime.millisecondsSinceEpoch
              .compareTo(a.startTime.millisecondsSinceEpoch));
      return filtered.take(limit).toList();
    }, context: 'getRecentSessionsForSubject');
  }

  Future<Result<int>> getTotalStudyTimeForSubject(String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all
          .where((s) => s.subjectId == subjectId)
          .fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    }, context: 'getTotalStudyTimeForSubject');
  }

  Future<Result<List<Session>>> getActive() async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.isActive).toList();
    }, context: 'getActive');
  }

  /// Total study time (in milliseconds) attributed to today.
  ///
  /// Each session that actually happened contributes the portion of its
  /// interval falling inside today's local calendar day: a session still
  /// running (`endTime == null`, status in-progress) counts up to now, and
  /// a session spanning midnight is split between the two days. Planned
  /// lessons that never started contribute nothing. For finished sessions
  /// with a recorded [Session.actualDurationMs] shorter than the wall-clock
  /// interval (e.g. paused time excluded by the study timer), the recorded
  /// duration is scaled into the day-overlap so paused time stays excluded.
  Future<Result<int>> getTodayDurationMs() async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.failure(allResult.error);
    final now = _clock.now();
    final dayStart = now.dateOnly;
    final dayEnd = DateTime(dayStart.year, dayStart.month, dayStart.day + 1);
    var totalMs = 0;
    for (final s in allResult.data!) {
      totalMs += _durationMsOnDay(s, dayStart, dayEnd, now);
    }
    return Result.success(totalMs);
  }

  /// Whether [s] actually started, as opposed to a merely booked/planned
  /// lesson (or one cancelled before it began) that must not count as
  /// study time. A recorded positive duration always proves the session
  /// happened, whatever its status bookkeeping says.
  static bool _sessionActuallyHappened(Session s) {
    return s.completed ||
        s.status == SessionStatus.completed ||
        s.status == SessionStatus.inProgress ||
        s.actualDurationMs > 0 ||
        (s.endTime != null &&
            s.status != SessionStatus.planned &&
            s.status != SessionStatus.cancelled);
  }

  /// Milliseconds of [s] falling inside `[dayStart, dayEnd)`.
  static int _durationMsOnDay(
    Session s,
    DateTime dayStart,
    DateTime dayEnd,
    DateTime now,
  ) {
    if (!_sessionActuallyHappened(s)) return 0;
    final start = s.startTime;
    final end = s.endTime;
    if (end != null) {
      final intervalMs = end.difference(start).inMilliseconds;
      if (intervalMs <= 0) {
        final startInDay =
            !start.isBefore(dayStart) && start.isBefore(dayEnd);
        return startInDay ? s.actualDurationMs : 0;
      }
      final overlapStart = start.isAfter(dayStart) ? start : dayStart;
      final overlapEnd = end.isBefore(dayEnd) ? end : dayEnd;
      if (!overlapEnd.isAfter(overlapStart)) return 0;
      final overlapMs = overlapEnd.difference(overlapStart).inMilliseconds;
      final effectiveMs = s.actualDurationMs > 0
          ? (s.actualDurationMs < intervalMs ? s.actualDurationMs : intervalMs)
          : intervalMs;
      return (effectiveMs * overlapMs) ~/ intervalMs;
    }
    if (s.status == SessionStatus.inProgress) {
      // Running session: count [startTime, now] ∩ day. A persisted
      // actualDurationMs ahead of the wall clock (clock skew only) wins.
      var effectiveEnd = now;
      if (s.actualDurationMs > 0) {
        final actualEnd = start.add(Duration(milliseconds: s.actualDurationMs));
        if (actualEnd.isAfter(effectiveEnd)) effectiveEnd = actualEnd;
      }
      return _overlapMs(start, effectiveEnd, dayStart, dayEnd);
    }
    // Legacy record that happened (actualDurationMs > 0) but never stored
    // an endTime: its interval is [startTime, startTime + actualDurationMs].
    if (s.actualDurationMs > 0) {
      final effectiveEnd = start.add(Duration(milliseconds: s.actualDurationMs));
      return _overlapMs(start, effectiveEnd, dayStart, dayEnd);
    }
    return 0;
  }

  static int _overlapMs(
    DateTime start,
    DateTime end,
    DateTime dayStart,
    DateTime dayEnd,
  ) {
    final overlapStart = start.isAfter(dayStart) ? start : dayStart;
    final overlapEnd = end.isBefore(dayEnd) ? end : dayEnd;
    if (!overlapEnd.isAfter(overlapStart)) return 0;
    return overlapEnd.difference(overlapStart).inMilliseconds;
  }

  /// Returns per-subject study time (in milliseconds) for today, keyed by
  /// `subjectId`. Sessions without a `subjectId` are omitted from the map.
  /// This powers the per-subject study-time breakdown injected into the mentor
  /// context (Vision Next-Term §3.1, `scenario_multisubject_juggling.md`).
  Future<Result<Map<String, int>>> getTodayDurationBySubject() async {
    final todayResult = await getByDate(_clock.now());
    return todayResult.map((sessions) {
      final bySubject = <String, int>{};
      for (final s in sessions) {
        final subjectId = s.subjectId;
        if (subjectId != null && subjectId.isNotEmpty) {
          bySubject[subjectId] = (bySubject[subjectId] ?? 0) + s.actualDurationMs;
        }
      }
      return bySubject;
    });
  }

  Future<Result<bool>> hasSchedulingConflict({
    required DateTime startTime,
    required int durationMinutes,
    String? excludeSessionId,
  }) async {
    try {
      final proposedEnd = startTime.add(Duration(minutes: durationMinutes));
      final all = box.values.toList();
      for (final s in all) {
        if (excludeSessionId != null && s.id == excludeSessionId) continue;
        final sEnd = s.endTime ??
            (s.plannedDurationMinutes != null
                ? s.startTime.add(Duration(minutes: s.plannedDurationMinutes!))
                : null);
        if (sEnd == null) continue;
        if (s.startTime.isBefore(proposedEnd) && sEnd.isAfter(startTime)) {
          return Result.success(true);
        }
      }
      return Result.success(false);
    } catch (e) {
      _logger.w('Error checking time conflict', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Session>>> getScheduledLessons() async {
    try {
      final all = box.values.toList();
      return Result.success(all.where((s) => s.status == SessionStatus.planned).toList());
    } catch (e) {
      _logger.w('Error getting scheduled lessons', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<int>> getTodaySessionCount() async {
    final todayResult = await getByDate(_clock.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    return Result.success(todayResult.data!.length);
  }

  Future<Result<int>> getTodayCompletedSessionCount() async {
    final todayResult = await getByDate(_clock.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    return Result.success(todayResult.data!.where((s) => s.completed).length);
  }

  /// Weekly duration for one explicit session [type], or for every type
  /// when [type] is null (#2686, canonical-study-time redirect).
  ///
  /// The type is a required argument with no default on purpose: a
  /// caller must state which sessions it means — `SessionType.focus` for
  /// a focus summary, or an explicit `type: null` for an all-types total
  /// such as the daily study cap — so a new summary screen cannot
  /// silently mix session types by forgetting the argument.
  Future<Result<int>> getWeeklyDurationMs({required SessionType? type}) async {
    return Result.capture(() async {
      final now = _clock.now();
      final weekAgo = now.subtract(Timeouts.week);
      final all = box.values.toList();
      return all
          .where(
              (s) => s.startTime.isAfter(weekAgo) && (type == null || s.type == type))
          .fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    }, context: 'getWeeklyDurationMs');
  }

  /// Today's stats for one explicit session [type], or for every type
  /// when [type] is null. See [getWeeklyDurationMs] for why the type is
  /// required with no default (#2686).
  Future<Result<Map<String, dynamic>>> getTodayStats(
      {required SessionType? type}) async {
    final now = _clock.now();
    final sessionsResult = await getByDate(now);
    if (sessionsResult.isFailure) return Result.failure(sessionsResult.error);
    final sessions = type == null
        ? sessionsResult.data!
        : sessionsResult.data!.where((s) => s.type == type).toList();
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    final completed = sessions.where((s) => s.completed).length;
    final plannedMinutes = sessions.fold<int>(0, (sum, s) =>
        sum + (s.plannedDurationMinutes ?? 0));

    return Result.success({
      'totalMs': totalMs,
      'totalSeconds': totalMs ~/ msPerSecond,
      'completedSessions': completed,
      'totalSessions': sessions.length,
      'plannedMinutes': plannedMinutes,
    });
  }

  Future<Result<Map<String, dynamic>>> getSubjectStats(String subjectId) async {
    final sessionsResult = await getBySubject(subjectId);
    if (sessionsResult.isFailure) return Result.failure(sessionsResult.error);
    final sessions = sessionsResult.data!;
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    final totalQuestions = sessions.fold<int>(0, (sum, s) => sum + s.questionsAnswered);
    final totalCorrect = sessions.fold<int>(0, (sum, s) => sum + s.correctAnswers);
    return Result.success({
      'totalSessions': sessions.length,
      'totalDurationMs': totalMs,
      'totalQuestions': totalQuestions,
      'totalCorrect': totalCorrect,
      'avgScore': totalQuestions > 0 ? (totalCorrect / totalQuestions * 100) : 0.0,
    });
  }

  Future<Result<List<Session>>> getStaleOrphaned() async {
    return Result.capture(() async {
      final now = DateTime.now();
      final all = box.values.toList();
      return all
          .where((s) =>
              s.endTime == null &&
              !s.completed &&
              s.startTime.isBefore(now.subtract(Timeouts.recentSessionWindow)))
          .toList();
    }, context: 'getStaleOrphaned');
  }

  Future<Result<void>> clearAll() async {
    return Result.capture(() async {
      await box.clear();
    }, context: 'clearAll');
  }

  Future<Result<int>> getConsecutiveStudyDays() async {
    return Result.capture(() async {
      final allResult = await getAll();
      if (allResult.isFailure) return 0;
      final all = allResult.data!;
      if (all.isEmpty) return 0;
      final studyDays = all.where((s) =>
        s.completed || s.actualDurationMs > 0
      ).map((s) =>
        s.startTime.dateOnly
      ).toSet().toList()..sort((a, b) => b.compareTo(a));
      int consecutive = 0;
      final now = _clock.now();
      final today = now.dateOnly;
      for (var i = 0; i < studyDays.length; i++) {
        // Calendar-day step: `Duration(days: i)` is an absolute 24h×i
        // span, which lands on 23:00/01:00 across a DST transition and
        // can never equal the calendar midnights stored in studyDays.
        final expected = DateTime(today.year, today.month, today.day - i);
        if (studyDays[i] == expected) {
          consecutive++;
        } else {
          break;
        }
      }
      return consecutive;
    }, context: 'getConsecutiveStudyDays');
  }
}
