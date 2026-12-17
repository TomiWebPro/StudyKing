import 'time_utils.dart';

/// Canonical adherence day-walk helpers (#2303,
/// architect-marker: canonical-streak-semantics).
///
/// Every adherence walk that decides whether a day counts must delegate
/// here instead of copying the anchor rules. The key rule is
/// **complete days only**: today is still accumulating sessions (the
/// day's row is rewritten after every session), so a low score today is
/// never a finished low day. Counting it would let a first short
/// session mid-day extend a low streak and trigger plan regeneration
/// before the day is over.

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
/// newest first.
///
/// Complete-day semantics ([dayScores] keys are calendar midnights,
/// [now] is the current instant):
/// - **partial today** (a record exists and is below [threshold]): not
///   counted - the walk starts at yesterday, so today can never extend
///   the streak while it is in progress;
/// - **finished today** (a record exists and is at/above [threshold]):
///   the low run ended today, so the result is empty;
/// - **absent today** (no record yet): yesterday's run is still
///   current.
///
/// Calendar days are stepped by `DateTime(year, month, day - 1)`
/// construction, never by elapsed `Duration` arithmetic, so 23h/25h
/// DST-transition days step correctly. A missing or non-low day breaks
/// the chain, so stale records from weeks ago never surface as a
/// current streak.
List<DateTime> lowAdherenceStreakDays(
  Map<DateTime, double> dayScores,
  DateTime now, {
  double threshold = 0.5,
}) {
  final today = now.dateOnly;
  final todayScore = dayScores[today];
  if (todayScore != null && todayScore >= threshold) return const [];
  final days = <DateTime>[];
  var expected = DateTime(today.year, today.month, today.day - 1);
  while (true) {
    final score = dayScores[expected];
    if (score == null || score >= threshold) break;
    days.add(expected);
    expected = DateTime(expected.year, expected.month, expected.day - 1);
  }
  return days;
}
