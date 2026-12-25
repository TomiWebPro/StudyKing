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
///
/// [restDays] are neutral exactly as in [adherenceStreaks]: they are
/// skipped by the anchor and by the backward walk, so a rest day
/// without a session never breaks the run and a session recorded on
/// one never extends it. They are never part of the returned days.
List<DateTime> currentStreakDays(
  Set<DateTime> qualifyingDays,
  DateTime now, {
  Set<DateTime> evaluatedDays = const {},
  Set<DateTime> restDays = const {},
}) {
  final days = qualifyingDays.map((d) => d.dateOnly).toSet();
  final evaluated = evaluatedDays.map((d) => d.dateOnly).toSet();
  final rest = restDays.map((d) => d.dateOnly).toSet();
  final today = now.dateOnly;

  // Mirrors the adherence walk: a rest day is skipped before any
  // score/evaluated rule, so a rest day today carrying a legacy record
  // cannot trigger the evaluated-today break and a rest day at the
  // anchor is walked over instead of returning empty.
  final streak = <DateTime>[];
  var cursor = today;
  var firstActiveDay = true;
  while (true) {
    if (rest.contains(cursor)) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
      continue;
    }
    if (!days.contains(cursor)) {
      if (firstActiveDay && cursor == today && !evaluated.contains(today)) {
        firstActiveDay = false;
        cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
        continue;
      }
      break;
    }
    streak.add(cursor);
    firstActiveDay = false;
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
  Set<DateTime> restDays = const {},
}) =>
    currentStreakDays(
      qualifyingDays,
      now,
      evaluatedDays: evaluatedDays,
      restDays: restDays,
    ).length;

/// Current-streak length for a session fetch [sessionsResult]:
/// a failure propagates unchanged (`Result.failure` with the fetch
/// error — never a successful 0), a successful read computes the
/// canonical length over its qualifying days. See file doc
/// (failure propagation, #979).
Result<int> currentStreakLengthFromSessionsResult(
  Result<List<Session>> sessionsResult,
  DateTime now, {
  Set<DateTime> restDays = const {},
}) =>
    sessionsResult.map(
      (sessions) => currentStreakLength(
        qualifyingStudyDays(sessions),
        now,
        restDays: restDays,
      ),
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

/// Canonical adherence-streak semantics (#520,
/// architect-marker: canonical-streak-semantics).
///
/// This is the single shared day walk for adherence streaks. Do not
/// copy the day-stepping, rest-day or threshold rules into a new
/// private walk:
///
/// - **Rest days are neutral.** The plan schedules no work on them, so
///   they neither extend nor break a run: a rest day without a session
///   must not end a streak, and a session recorded on a rest day must
///   not add a streak day. Callers pass the plan's rest days as
///   `restDays`.
/// - **Evaluated days only.** An adherence record evaluates its day as
///   soon as it exists, so a day present in the scores below the
///   threshold breaks the current streak even when it is today. A
///   missing day only gets the in-progress grace for today: a missing
///   day before today breaks the streak, so stale records from weeks
///   ago never surface as current.
/// - **Calendar-day stepping** uses [addCalendarDays] (wall-clock
///   construction), never elapsed `Duration` arithmetic, so 23h/25h
///   DST-transition days step correctly.

/// The current and best adherence streaks over [dayScores].
///
/// [dayScores] maps calendar days to their mean adherence score,
/// [restDays] are the plan's rest days (neutral), and [threshold] is
/// the minimum score for a day to qualify. [now] is the current
/// instant; its calendar day anchors the current streak.
({int current, int best}) adherenceStreaks(
  Map<DateTime, double> dayScores,
  DateTime now, {
  Set<DateTime> restDays = const {},
  double threshold = 0.5,
}) {
  final scores = <DateTime, double>{
    for (final entry in dayScores.entries) entry.key.dateOnly: entry.value,
  };
  final rest = restDays.map((day) => day.dateOnly).toSet();
  return (
    current: _currentStreak(scores, now.dateOnly, rest, threshold),
    best: _bestStreak(scores, rest, threshold),
  );
}

/// Consecutive qualifying days ending today, walking backwards and
/// bridging rest days. Today may be missing (still in progress); every
/// other missing day, and any evaluated day below [threshold], ends
/// the run.
int _currentStreak(
  Map<DateTime, double> scores,
  DateTime today,
  Set<DateTime> restDays,
  double threshold,
) {
  var streak = 0;
  var walk = today;
  var firstActiveDay = true;
  while (true) {
    if (restDays.contains(walk)) {
      walk = addCalendarDays(walk, -1);
      continue;
    }
    final score = scores[walk];
    if (score == null) {
      if (firstActiveDay && walk == today) {
        firstActiveDay = false;
        walk = addCalendarDays(walk, -1);
        continue;
      }
      break;
    }
    if (score < threshold) break;
    streak++;
    firstActiveDay = false;
    walk = addCalendarDays(walk, -1);
  }
  return streak;
}

/// Longest run of qualifying days, bridging rest days: a gap only
/// breaks the run when a non-rest day is missing.
int _bestStreak(
  Map<DateTime, double> scores,
  Set<DateTime> restDays,
  double threshold,
) {
  // Rest days are neutral here too: a score recorded on one is not a run
  // day, matching the current walk (which skips rest days before reading
  // their score). Filtering first keeps one rest-day rule in both walks.
  final goodDays =
      scores.entries
          .where(
            (entry) =>
                entry.value >= threshold && !restDays.contains(entry.key),
          )
          .map((entry) => entry.key)
          .toList()
        ..sort();
  var best = 0;
  var run = 0;
  DateTime? previous;
  for (final day in goodDays) {
    run = previous != null && _onlyRestDaysBetween(previous, day, restDays)
        ? run + 1
        : 1;
    if (run > best) best = run;
    previous = day;
  }
  return best;
}

/// Whether every calendar day strictly between [earlier] and [later]
/// is a rest day, so a run of qualifying days continues across them.
bool _onlyRestDaysBetween(
  DateTime earlier,
  DateTime later,
  Set<DateTime> restDays,
) {
  var day = addCalendarDays(earlier, 1);
  while (day.isBefore(later)) {
    if (!restDays.contains(day)) return false;
    day = addCalendarDays(day, 1);
  }
  return day == later;
}

/// Mean adherence score per calendar day from per-session entries.
///
/// Adherence records are written per finished session (several per
/// day), so day-based stats must first collapse them to one mean value
/// per calendar day.
Map<DateTime, double> meanScoreByDay(
    Iterable<({DateTime date, double score})> entries) {
  final totals = <DateTime, double>{};
  final counts = <DateTime, int>{};
  for (final entry in entries) {
    final day = entry.date.dateOnly;
    totals[day] = (totals[day] ?? 0.0) + entry.score;
    counts[day] = (counts[day] ?? 0) + 1;
  }
  return {
    for (final day in totals.keys) day: totals[day]! / counts[day]!,
  };
}

/// The consecutive low-adherence calendar days ending before today,
/// newest first (#2303, complete-day semantics).
///
/// [dayScores] maps calendar midnights to their mean score, [now] is
/// the current instant and [restDays] are neutral exactly as in
/// [adherenceStreaks] (skipped by the anchor and the walk):
/// - **partial today** (a record exists and is below [threshold]): not
///   counted - the walk starts at yesterday, so today can never extend
///   the streak while it is in progress;
/// - **finished today** (a record exists and is at/above [threshold]):
///   the low run ended today, so the result is empty;
/// - **absent today** (no record yet): yesterday's run is still
///   current.
///
/// Calendar days are stepped by [addCalendarDays] (wall-clock
/// construction), never by elapsed `Duration` arithmetic, so 23h/25h
/// DST-transition days step correctly. A missing or non-low day breaks
/// the chain, so stale records from weeks ago never surface as a
/// current streak.
List<DateTime> lowAdherenceStreakDays(
  Map<DateTime, double> dayScores,
  DateTime now, {
  double threshold = 0.5,
  Set<DateTime> restDays = const {},
}) {
  final today = now.dateOnly;
  final rest = restDays.map((d) => d.dateOnly).toSet();
  final todayScore = rest.contains(today) ? null : dayScores[today];
  if (todayScore != null && todayScore >= threshold) return const [];
  final days = <DateTime>[];
  var expected = addCalendarDays(today, -1);
  while (true) {
    if (rest.contains(expected)) {
      expected = addCalendarDays(expected, -1);
      continue;
    }
    final score = dayScores[expected];
    if (score == null || score >= threshold) break;
    days.add(expected);
    expected = addCalendarDays(expected, -1);
  }
  return days;
}
