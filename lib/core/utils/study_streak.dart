import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/time_utils.dart';

/// Canonical study-streak semantics (#351,
/// architect-marker: canonical-streak-semantics).
///
/// This is the single shared implementation every streak walk must
/// delegate to — do not copy the anchor or qualifying-day rules into a
/// new walk:
///
/// - **Anchor (today-or-yesterday grace):** the current streak ends
///   today, or yesterday when nothing qualifying has happened yet
///   today. A latest qualifying day older than yesterday is stale and
///   the current streak is 0. Exception: when today is already an
///   *evaluated* day (the caller passes it via `evaluatedDays` —
///   adherence records evaluate a day as soon as a record exists)
///   and today does not qualify, the streak breaks at today instead
///   of falling back to yesterday. Session walks pass no evaluated
///   days: a planned/cancelled lesson today means study has simply
///   not happened yet today, so the grace anchor holds.
/// - **Qualifying study day (sessions):** real study only. A session
///   cancelled (explicit [SessionStatus.cancelled]) never qualifies,
///   and the legacy `completed` bool alone never qualifies either —
///   cancelling/dismissing a planned lesson historically persisted
///   `completed: true` with zero duration. A session qualifies when
///   it recorded a positive [Session.actualDurationMs] (cancelled
///   excluded), or when it carries the explicit
///   [SessionStatus.completed] status with a real
///   `[startTime, endTime)` interval (legacy tutor/focus completions
///   that persisted status + endTime but no duration). A zero-duration
///   planned session therefore does not qualify.
/// - **Adherence walks** supply their own qualifying-day set (e.g.
///   mean score below/above a threshold); anchor and day-stepping
///   still come from here.
/// - **Calendar-day stepping** is by `DateTime(year, month, day - n)`
///   construction, never elapsed `Duration` arithmetic, so 23h/25h
///   DST-transition days step correctly.
/// - **Failure propagation (#979, architect-marker: failure-as-empty
///   @ 92addd5e):** a failed read is never a successful 0-day streak.
///   Walks that fetch sessions delegate to
///   [currentStreakLengthFromSessionsResult], which inherits the
///   fetch `Result` via `map` — a failure stays a failure with the
///   original error, and only a successful (possibly empty) read
///   computes a length. Adherence walks likewise propagate their
///   fetch failure at the fetch site (repository returns
///   `Result.failure`, summary provider throws) and pass only
///   successful qualifying-day sets to the pure functions here;
///   [currentStreakLengthFromResult] is the same `map` inheritance
///   for an already-fetched qualifying-day set. Never substitute
///   `data ?? 0` for a failed streak read.
bool sessionQualifiesForStudyStreak(Session session) {
  if (session.status == SessionStatus.cancelled) return false;
  if (session.actualDurationMs > 0) return true;
  return session.status == SessionStatus.completed &&
      session.endTime != null &&
      session.endTime!.isAfter(session.startTime);
}

/// The distinct calendar days on which [sessions] contain real study
/// (see [sessionQualifiesForStudyStreak]).
Set<DateTime> qualifyingStudyDays(Iterable<Session> sessions) => sessions
    .where(sessionQualifiesForStudyStreak)
    .map((s) => s.startTime.dateOnly)
    .toSet();

/// The days of the current streak ending at [now], newest first,
/// under the today-or-yesterday anchor (see file doc). Empty when
/// neither today nor yesterday qualifies, or when today is in
/// [evaluatedDays] but does not qualify (the day has already been
/// evaluated as a non-qualifying day, so no grace fallback).
List<DateTime> currentStreakDays(
  Set<DateTime> qualifyingDays,
  DateTime now, {
  Set<DateTime> evaluatedDays = const {},
}) {
  final days = qualifyingDays.map((d) => d.dateOnly).toSet();
  final today = now.dateOnly;
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  if (!days.contains(today) &&
      evaluatedDays.map((d) => d.dateOnly).contains(today)) {
    return const [];
  }
  var cursor = days.contains(today) ? today : yesterday;
  if (!days.contains(cursor)) return const [];
  final streak = <DateTime>[];
  while (days.contains(cursor)) {
    streak.add(cursor);
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
  }
  return streak;
}

/// Length of the current streak over [qualifyingDays] anchored at
/// [now] (today-or-yesterday grace). See [currentStreakDays].
int currentStreakLength(
  Set<DateTime> qualifyingDays,
  DateTime now, {
  Set<DateTime> evaluatedDays = const {},
}) =>
    currentStreakDays(qualifyingDays, now, evaluatedDays: evaluatedDays)
        .length;

/// Current-streak length for a session fetch [sessionsResult]:
/// a failure propagates unchanged (`Result.failure` with the fetch
/// error — never a successful 0), a successful read computes the
/// canonical length over its qualifying days. See file doc
/// (failure propagation, #979).
Result<int> currentStreakLengthFromSessionsResult(
  Result<List<Session>> sessionsResult,
  DateTime now,
) =>
    sessionsResult.map(
      (sessions) =>
          currentStreakLength(qualifyingStudyDays(sessions), now),
    );

/// Current-streak length for an already-fetched qualifying-day set
/// carried in a [Result]: failure propagates unchanged via `map`,
/// success computes [currentStreakLength]. See file doc (failure
/// propagation, #979).
Result<int> currentStreakLengthFromResult(
  Result<Set<DateTime>> qualifyingDaysResult,
  DateTime now, {
  Set<DateTime> evaluatedDays = const {},
}) =>
    qualifyingDaysResult.map(
      (days) => currentStreakLength(
        days,
        now,
        evaluatedDays: evaluatedDays,
      ),
    );

/// Length of the longest run of consecutive calendar days in
/// [qualifyingDays]; a missing day breaks the run.
int longestStreakLength(Set<DateTime> qualifyingDays) {
  if (qualifyingDays.isEmpty) return 0;
  final days = qualifyingDays.map((d) => d.dateOnly).toSet().toList()
    ..sort();
  var best = 1;
  var run = 1;
  for (var i = 1; i < days.length; i++) {
    final previous = days[i - 1];
    final expectedPrevious =
        DateTime(days[i].year, days[i].month, days[i].day - 1);
    if (expectedPrevious == previous) {
      run++;
      if (run > best) best = run;
    } else {
      run = 1;
    }
  }
  return best;
}
