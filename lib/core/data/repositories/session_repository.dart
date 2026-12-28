import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/study_time.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';

/// Session storage shared by every profile.
///
/// The Hive box holds every student's rows, so every per-student read takes
/// a required `studentId` and filters at this boundary (#2876): a read that
/// forgets the filter silently mixes profiles into daily caps, mentor
/// context and dashboard stats. Methods that are intentionally global are
/// marked "Global" in their doc comment and must stay limited to
/// backup/export and cross-profile maintenance; feature code showing one
/// student's data must use a student-scoped read.
class SessionRepository extends Repository<Session> {
  static final Logger _logger = const Logger('SessionRepository');
  final Clock _clock;

  /// Sessions this process is actually running, with the studied time and
  /// clock reading at registration. Only these rows may be counted up to
  /// "now" by [getTodayDurationMs]; anything else left `inProgress` in Hive
  /// is a crashed/paused orphan whose downtime must not count (#1884).
  final Map<String, _LiveSession> _liveSessions = {};

  SessionRepository({Clock? clock}) : _clock = clock ?? SystemClock(), super(boxName: HiveBoxNames.sessionsTyped);

  /// Marks [sessionId] as running in this process.
  ///
  /// [baseElapsedMs] is the studied time already accumulated before
  /// [at] (e.g. when resuming after a pause), so elapsed time is
  /// `baseElapsedMs + (now - at)` and paused gaps never count.
  void registerLiveSession(String sessionId, {int baseElapsedMs = 0, DateTime? at}) {
    _liveSessions[sessionId] = _LiveSession(
      baseElapsedMs: baseElapsedMs,
      registeredAt: at ?? _clock.now(),
    );
  }

  /// Stops counting [sessionId] up to "now" (completed, cancelled or paused).
  void unregisterLiveSession(String sessionId) {
    _liveSessions.remove(sessionId);
  }

  Future<Result<void>> init() {
    return openBox(HiveBoxNames.sessionsTyped);
  }

  @override
  Future<Result<void>> save(String key, Session item) async {
    return super.put(key, item);
  }

  /// Global: raw cross-profile listing for backup/export and cross-profile
  /// maintenance. Never use it to render one student's data.
  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.capture(() async {
      final sessions = box.values.toList();
      sessions.sort((a, b) => b.startTime.compareTo(a.startTime));
      return sessions;
    }, context: 'getAll');
  }

  /// One student's sessions starting on [date]'s local calendar day.
  Future<Result<List<Session>>> getByDate(
    String studentId,
    DateTime date,
  ) async {
    return Result.capture(() async {
      final start = date.dateOnly;
      // Calendar-day bound: DST-transition days are 23h/25h long, so a fixed
      // 24h span (`start.add(Timeouts.day)`) is not the next local midnight.
      final end = DateTime(start.year, start.month, start.day + 1);
      final all = box.values.toList();
      final filtered = all
          .where(
            (s) =>
                s.studentId == studentId &&
                !s.startTime.isBefore(start) &&
                s.startTime.isBefore(end),
          )
          .toList();
      return filtered;
    }, context: 'getByDate');
  }

  /// Global: type filter across every profile (export/grouping only).
  Future<Result<List<Session>>> getByType(SessionType type) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.type == type).toList();
    }, context: 'getByType');
  }

  Future<Result<List<Session>>> getByStudent(String studentId) async {
    // Implemented on top of the virtual [getAll] (sorted newest-first)
    // so hand-written fakes that only override `getAll` keep serving
    // student-scoped reads honestly instead of hitting an unopened box.
    // The real [getAll] captures box errors into a failure Result, and
    // a throwing override propagates to the caller's catch — matching
    // the previous direct-`getAll` callers' failure semantics.
    final allResult = await getAll();
    if (allResult.isFailure) return allResult;
    return Result.success(
      (allResult.data ?? const <Session>[])
          .where((s) => s.studentId == studentId)
          .toList(),
    );
  }

  /// Subject-scoped: a subject id belongs to exactly one profile's subject,
  /// so this is already student-bounded. Use [getByStudentAndSubject] when
  /// the student id is available too.
  Future<Result<List<Session>>> getBySubject(String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.subjectId == subjectId).toList();
    }, context: 'getBySubject');
  }

  Future<Result<List<Session>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all
          .where((s) => s.studentId == studentId && s.subjectId == subjectId)
          .toList();
    }, context: 'getByStudentAndSubject');
  }

  /// Subject-scoped (a subject id belongs to one profile's subject), like
  /// [getBySubject]; no student filter is needed at this boundary.
  Future<Result<List<Session>>> getRecentSessionsForSubject(
    String subjectId, {
    int limit = 10,
  }) async {
    return Result.capture(() async {
      final all = box.values.toList();
      final filtered = all.where((s) => s.subjectId == subjectId).toList();
      filtered.sort(
        (a, b) => b.startTime.millisecondsSinceEpoch.compareTo(
          a.startTime.millisecondsSinceEpoch,
        ),
      );
      return filtered.take(limit).toList();
    }, context: 'getRecentSessionsForSubject');
  }

  /// Subject-scoped (a subject id belongs to one profile's subject).
  Future<Result<int>> getTotalStudyTimeForSubject(String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      final now = _clock.now();
      return all
          .where((s) => s.subjectId == subjectId)
          .fold<int>(0, (sum, s) => sum + creditedStudyDurationMs(s, now));
    }, context: 'getTotalStudyTimeForSubject');
  }

  /// One student's currently running sessions.
  Future<Result<List<Session>>> getActive(String studentId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.studentId == studentId && s.isActive).toList();
    }, context: 'getActive');
  }

  /// Total study time (in milliseconds) attributed to today.
  ///
  /// Each session that actually happened contributes the portion of its
  /// interval falling inside today's local calendar day: a session this
  /// process is running counts its studied time (never app downtime after
  /// a crash), and a session spanning midnight is split between the two
  /// days. Planned lessons that never started contribute nothing. For
  /// finished sessions with a recorded [Session.actualDurationMs] shorter
  /// than the wall-clock interval (e.g. paused time excluded by the study
  /// timer), the recorded duration is scaled into the day-overlap so
  /// paused time stays excluded.
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.propagate(allResult);
    final now = _clock.now();
    final dayStart = now.dateOnly;
    final dayEnd = DateTime(dayStart.year, dayStart.month, dayStart.day + 1);
    var totalMs = 0;
    for (final s in allResult.data!) {
      if (s.studentId != studentId) continue;
      totalMs += _creditedMsInWindow(s, dayStart, dayEnd, now);
    }
    return Result.success(totalMs);
  }

  /// Whether [s] actually started, as opposed to a merely booked/planned
  /// lesson (or one cancelled before it began) that must not count as
  /// study time. A recorded positive duration always proves the session
  /// happened, whatever its status bookkeeping says.
  ///
  /// This is the canonical "session happened" predicate for the whole app:
  /// study-time folds, late-night/wellbeing checks and mentor prompt context
  /// must all use it instead of re-deriving their own filter, so a booked or
  /// cancelled lesson is never counted as studied anywhere (#2839). The
  /// definition lives in `study_time.dart` ([sessionWasStudied]) next to the
  /// window-credit rules so there is exactly one.
  static bool sessionActuallyHappened(Session s) => sessionWasStudied(s);

  /// Whether [s] counts as a lesson in completion/progress denominators.
  ///
  /// Answers a different question than [sessionActuallyHappened]: a lesson
  /// assigned to the student still counts before it is held (it is
  /// "remaining"), and a held one counts as completed. A cancelled lesson
  /// never counts - it cannot complete and cannot remain - even when some
  /// time was recorded before the cancellation; that time is still credited
  /// by the study-time folds ([creditedStudyDurationMs]) which is why the two
  /// predicates must not be conflated (#1692).
  static bool sessionCountsForCompletion(Session s) =>
      s.status != SessionStatus.cancelled;

  /// Lesson identity is independent of whether the session has started.
  /// A non-tutoring session can still carry explicit lesson links (#1518).
  static bool isLessonSession(Session s) =>
      s.type == SessionType.tutoring || s.lessonIds.isNotEmpty;

  /// [creditedStudyMsInWindow] for one session, counting only studied time
  /// of a running session.
  ///
  /// The canonical rule credits an `inProgress` row up to "now"; for a row
  /// left behind by a crash or a pause that span is app downtime, not study
  /// time (#1884). A row this process is actually running counts from its
  /// registration ([_LiveSession]); anything else counts only its persisted
  /// [Session.actualDurationMs]. Materialising the studied interval as an
  /// end time keeps the canonical overlap/scaling rules for the rest.
  int _creditedMsInWindow(
    Session s,
    DateTime dayStart,
    DateTime dayEnd,
    DateTime now,
  ) {
    if (s.status == SessionStatus.inProgress && s.endTime == null) {
      var studiedMs =
          _liveSessions[s.id]?.elapsedMsAt(now) ?? s.actualDurationMs;
      // The timer stops at the planned duration (#3483).
      final plannedMs = s.plannedDuration?.inMilliseconds;
      if (plannedMs != null && studiedMs > plannedMs) studiedMs = plannedMs;
      s = s.copyWith(
        endTime: s.startTime.add(Duration(milliseconds: studiedMs)),
        actualDurationMs: studiedMs,
      );
    }
    return creditedStudyMsInWindow(s, dayStart, dayEnd, now);
  }


  /// Returns per-subject study time (in milliseconds) for today, keyed by
  /// `subjectId`. Sessions without a `subjectId` are omitted from the map.
  /// This powers the per-subject study-time breakdown injected into the mentor
  /// context (Vision Next-Term §3.1, `scenario_multisubject_juggling.md`).
  ///
  /// Uses the same day bounds and [creditedStudyMsInWindow] split as
  /// [getTodayDurationMs], so the map is a true partition of the day's total:
  /// a running session contributes its elapsed time and a midnight-spanning
  /// session only the share inside today.
  Future<Result<Map<String, int>>> getTodayDurationBySubject(
    String studentId,
  ) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.propagate(allResult);
    final now = _clock.now();
    final dayStart = now.dateOnly;
    final dayEnd = DateTime(dayStart.year, dayStart.month, dayStart.day + 1);
    final bySubject = <String, int>{};
    for (final s in allResult.data!) {
      if (s.studentId != studentId) continue;
      final subjectId = s.subjectId;
      if (subjectId == null || subjectId.isEmpty) continue;
      bySubject[subjectId] = (bySubject[subjectId] ?? 0) +
          _creditedMsInWindow(s, dayStart, dayEnd, now);
    }
    return Result.success(bySubject);
  }

  Future<Result<bool>> hasSchedulingConflict({
    required String studentId,
    required DateTime startTime,
    required int durationMinutes,
    String? excludeSessionId,
  }) async {
    try {
      final proposedEnd = startTime.add(Duration(minutes: durationMinutes));
      final all = box.values.toList();
      for (final s in all) {
        if (s.studentId != studentId) continue;
        if (excludeSessionId != null && s.id == excludeSessionId) continue;
        final sEnd =
            s.endTime ??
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
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.storageGetAll,
          technicalDetail: e.toString(),
        ),
      );
    }
  }

  /// One student's booked (planned) lessons.
  Future<Result<List<Session>>> getScheduledLessons(String studentId) async {
    try {
      final all = box.values.toList();
      return Result.success(
        all
            .where(
              (s) =>
                  s.studentId == studentId && s.status == SessionStatus.planned,
            )
            .toList(),
      );
    } catch (e) {
      _logger.w('Error getting scheduled lessons', e);
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.storageGetAll,
          technicalDetail: e.toString(),
        ),
      );
    }
  }

  Future<Result<int>> getTodaySessionCount(String studentId) async {
    final todayResult = await getByDate(studentId, _clock.now());
    if (todayResult.isFailure) return Result.propagate(todayResult);
    return Result.success(todayResult.data!.length);
  }

  Future<Result<int>> getTodayCompletedSessionCount(String studentId) async {
    final todayResult = await getByDate(studentId, _clock.now());
    if (todayResult.isFailure) return Result.propagate(todayResult);
    return Result.success(todayResult.data!.where((s) => s.completed).length);
  }

  /// Weekly duration for one student's sessions of one explicit [type], or
  /// for every type when [type] is null (#2686, canonical-study-time
  /// redirect).
  ///
  /// The type is a required argument with no default on purpose: a
  /// caller must state which sessions it means — `SessionType.focus` for
  /// a focus summary, or an explicit `type: null` for an all-types total
  /// such as the daily study cap — so a new summary screen cannot
  /// silently mix session types by forgetting the argument.
  Future<Result<int>> getWeeklyDurationMs({
    required String studentId,
    required SessionType? type,
  }) async {
    return Result.capture(() async {
      // Calendar week (Monday midnight to Monday midnight) from the canonical
      // helpers: a rolling 7×24h window drifts by an hour across DST and
      // disagrees with the digest/adherence week (#1148).
      final now = _clock.now();
      final weekStart = startOfWeek(now);
      final weekEnd = startOfNextWeek(now);
      final all = box.values.toList();
      return all
          .where(
            (s) =>
                s.studentId == studentId &&
                !s.startTime.isBefore(weekStart) &&
                s.startTime.isBefore(weekEnd) &&
                (type == null || s.type == type),
          )
          .fold<int>(0, (sum, s) => sum + creditedStudyDurationMs(s, now));
    }, context: 'getWeeklyDurationMs');
  }

  /// Today's stats for one student's sessions of one explicit [type], or
  /// for every type when [type] is null. See [getWeeklyDurationMs] for why
  /// the type is required with no default (#2686).
  Future<Result<Map<String, dynamic>>> getTodayStats({
    required String studentId,
    required SessionType? type,
  }) async {
    final now = _clock.now();
    final sessionsResult = await getByDate(studentId, now);
    if (sessionsResult.isFailure) return Result.propagate(sessionsResult);
    final sessions = type == null
        ? sessionsResult.data!
        : sessionsResult.data!.where((s) => s.type == type).toList();
    final totalMs = sessions.fold<int>(
      0,
      (sum, s) => sum + creditedStudyDurationMs(s, now),
    );
    final completed = sessions.where((s) => s.completed).length;
    final plannedMinutes = sessions.fold<int>(
      0,
      (sum, s) => sum + (s.plannedDurationMinutes ?? 0),
    );

    return Result.success({
      'totalMs': totalMs,
      'totalSeconds': totalMs ~/ msPerSecond,
      'completedSessions': completed,
      'totalSessions': sessions.length,
      'plannedMinutes': plannedMinutes,
    });
  }

  Future<Result<Map<String, dynamic>>> getSubjectStats(
    String studentId,
    String subjectId,
  ) async {
    final sessionsResult = await getBySubject(subjectId);
    if (sessionsResult.isFailure) return Result.propagate(sessionsResult);
    final sessions = sessionsResult.data!
        .where((s) => s.studentId == studentId)
        .toList();
    final now = _clock.now();
    final totalMs = sessions.fold<int>(
      0,
      (sum, s) => sum + creditedStudyDurationMs(s, now),
    );
    final totalQuestions = sessions.fold<int>(
      0,
      (sum, s) => sum + s.questionsAnswered,
    );
    final totalCorrect = sessions.fold<int>(
      0,
      (sum, s) => sum + s.correctAnswers,
    );
    return Result.success({
      'totalSessions': sessions.length,
      'totalDurationMs': totalMs,
      'totalQuestions': totalQuestions,
      'totalCorrect': totalCorrect,
      'avgScore': totalQuestions > 0
          ? (totalCorrect / totalQuestions * 100)
          : 0.0,
    });
  }

  /// Global: abandoned in-progress rows across every profile, for the
  /// startup orphan cleanup. Maintenance, not a feature read.
  Future<Result<List<Session>>> getStaleOrphaned() async {
    return Result.capture(() async {
      final now = DateTime.now();
      final all = box.values.toList();
      return all
          .where(
            (s) =>
                s.endTime == null &&
                !s.completed &&
                s.startTime.isBefore(
                  now.subtract(Timeouts.recentSessionWindow),
                ),
          )
          .toList();
    }, context: 'getStaleOrphaned');
  }

  Future<Result<void>> clearAll() async {
    return Result.capture(() async {
      await box.clear();
    }, context: 'clearAll');
  }

  /// [getConsecutiveStudyDays] for one student's sessions only.
  Future<Result<int>> getStudentStudyStreak(
    String studentId, {
    Set<DateTime> restDays = const {},
  }) async => currentStreakLengthFromSessionsResult(
    await getByStudent(studentId),
    _clock.now(),
    restDays: restDays,
  );

  /// The student's current study streak in days.
  ///
  /// A failed session read is propagated as [Result.failure], never
  /// reported as a plausible "0-day streak" success
  /// (architect-marker: failure-as-empty): consumers must show an
  /// error/unknown state instead of telling the student their streak
  /// is zero.
  ///
  /// [restDays] are the active plan's planned rest days (see
  /// [PersonalLearningPlan.restDays]): they are neutral in the walk, so
  /// a rest day without study neither breaks nor extends the run
  /// (#3958). Callers that cannot read the plan keep the default empty
  /// set - a failed plan read must fall back to today's behaviour, never
  /// to a zeroed streak.
  Future<Result<int>> getConsecutiveStudyDays({
    Set<DateTime> restDays = const {},
  }) async {
    // Canonical streak semantics (#351/#979): today-or-yesterday
    // anchor and real-study qualifying days live in study_streak.dart,
    // and a failed session read propagates as Result.failure via
    // currentStreakLengthFromSessionsResult — never a successful 0.
    // Cancelled / zero-duration sessions do not qualify.
    return currentStreakLengthFromSessionsResult(
      await getAll(),
      _clock.now(),
      restDays: restDays,
    );
  }
}

/// One running session as seen by this process: studied time already
/// accumulated when it was registered plus the wall time since, so a
/// resumed session continues from its persisted elapsed time instead of
/// re-counting the pause gap (#1884).
class _LiveSession {
  const _LiveSession({required this.baseElapsedMs, required this.registeredAt});

  final int baseElapsedMs;
  final DateTime registeredAt;

  int elapsedMsAt(DateTime now) {
    final since = now.difference(registeredAt).inMilliseconds;
    return baseElapsedMs + (since > 0 ? since : 0);
  }
}
