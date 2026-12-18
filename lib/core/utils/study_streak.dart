import 'time_utils.dart';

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
