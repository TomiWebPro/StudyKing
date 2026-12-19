import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';

/// Longest a timer session can run: the focus timer's ceiling. Bounds the
/// credited time of a running session that never recorded a planned
/// duration.
const Duration maxTimerSessionDuration = Duration(minutes: 180);

/// Wall-clock span (in milliseconds) of a session as of [now].
///
/// The one duration rule behind [creditedStudyDurationMs] and the teaching
/// session model's `TutorSession.durationAt` - architect-marker:
/// canonical-study-time. Do not re-derive it at a call site:
///
/// - A positive [actualDurationMs] wins: a timer measured it.
/// - A cancelled session is 0: a missed lesson is not study time, even
///   though dismissal writes an end time.
/// - An [endTime] credits its span, never a negative amount (legacy rows).
/// - A running session credits elapsed time. When [runningCap] is given it
///   is the ceiling (the focus timer would have stopped there); without it
///   the span is uncapped, so a lesson can legitimately run over time.
/// - A booked/planned lesson or a terminal row without an end time credits
///   0: planned minutes are not studied minutes.
int sessionSpanMs({
  required DateTime startTime,
  DateTime? endTime,
  required SessionStatus status,
  required DateTime now,
  int actualDurationMs = 0,
  Duration? runningCap,
}) {
  if (actualDurationMs > 0) return actualDurationMs;
  if (status == SessionStatus.cancelled) return 0;
  if (endTime != null) {
    final spanMs = endTime.difference(startTime).inMilliseconds;
    return spanMs < 0 ? 0 : spanMs;
  }
  if (status == SessionStatus.inProgress) {
    final elapsedMs = now.difference(startTime).inMilliseconds;
    if (elapsedMs <= 0) return 0;
    if (runningCap == null) return elapsedMs;
    final capMs = runningCap.inMilliseconds;
    return elapsedMs > capMs ? capMs : elapsedMs;
  }
  return 0;
}

/// Study time (in milliseconds) credited to [session] as of [now].
///
/// Canonical rule shared by session-history dismissal, the lesson query
/// totals and the session-repository folds (#2562, architect-marker:
/// canonical-study-time). Delegates to [sessionSpanMs]; the timer cap only
/// applies to running sessions that never recorded a duration.
int creditedStudyDurationMs(Session session, DateTime now) {
  return sessionSpanMs(
    startTime: session.startTime,
    endTime: session.endTime,
    status: session.status,
    now: now,
    actualDurationMs: session.actualDurationMs,
    runningCap: session.plannedDuration ?? maxTimerSessionDuration,
  );
}
/// Whether [s] actually started, as opposed to a merely booked/planned
/// lesson (or one cancelled before it began) that must not count as
/// study time. A recorded positive duration always proves the session
/// happened, whatever its status bookkeeping says.
///
/// This is the canonical "session happened" predicate for the whole app:
/// study-time folds, late-night/wellbeing checks and mentor prompt context
/// must all use it instead of re-deriving their own filter, so a booked or
/// cancelled lesson is never counted as studied anywhere (#2839). Existing
/// callers reach it through [SessionRepository.sessionActuallyHappened].
bool sessionWasStudied(Session s) {
  return s.completed ||
      s.status == SessionStatus.completed ||
      s.status == SessionStatus.inProgress ||
      s.actualDurationMs > 0 ||
      (s.endTime != null &&
          s.status != SessionStatus.planned &&
          s.status != SessionStatus.cancelled);
}

/// Milliseconds of [session] credited inside `[windowStart, windowEnd)` as
/// of [now].
///
/// Window-aware companion of [creditedStudyDurationMs], shared by every
/// day/week aggregate so there is one definition of "study time in a
/// window" (#530, architect-marker: canonical-study-time):
///
/// - Only a session that actually happened ([sessionWasStudied])
///   contributes; a booked lesson that never started or a cancelled one
///   credits nothing.
/// - The session's interval is clipped to the window: a session spanning
///   midnight is split between the two days.
/// - For a finished session whose recorded [Session.actualDurationMs] is
///   shorter than its wall-clock interval (paused time excluded by the
///   timer), the recorded duration is scaled into the overlap so paused
///   time stays excluded; a longer recorded duration is capped at the
///   interval.
/// - A running session credits its elapsed time up to [now] (and never
///   past a persisted actual duration).
int creditedStudyMsInWindow(
  Session session,
  DateTime windowStart,
  DateTime windowEnd,
  DateTime now,
) {
  if (!sessionWasStudied(session)) return 0;
  final start = session.startTime;
  final end = session.endTime;
  if (end != null) {
    final intervalMs = end.difference(start).inMilliseconds;
    if (intervalMs <= 0) {
      final startInWindow =
          !start.isBefore(windowStart) && start.isBefore(windowEnd);
      return startInWindow ? session.actualDurationMs : 0;
    }
    final overlapStart = start.isAfter(windowStart) ? start : windowStart;
    final overlapEnd = end.isBefore(windowEnd) ? end : windowEnd;
    if (!overlapEnd.isAfter(overlapStart)) return 0;
    final overlapMs = overlapEnd.difference(overlapStart).inMilliseconds;
    final effectiveMs = session.actualDurationMs > 0
        ? (session.actualDurationMs < intervalMs
            ? session.actualDurationMs
            : intervalMs)
        : intervalMs;
    return (effectiveMs * overlapMs) ~/ intervalMs;
  }
  if (session.status == SessionStatus.inProgress) {
    // Running session: count [startTime, now] ∩ window. A persisted
    // actualDurationMs ahead of the wall clock (clock skew only) wins.
    var effectiveEnd = now;
    // The timer stops at the planned duration, so a running row never
    // honestly claims more than that: counting the extra wall-clock time
    // made today's total drop when the row was later finalized with its
    // credited time (#3483). Legacy rows without a planned duration keep
    // the plain wall-clock count (#879).
    final planned = session.plannedDuration;
    if (planned != null) {
      final capEnd = start.add(planned);
      if (effectiveEnd.isAfter(capEnd)) effectiveEnd = capEnd;
    }
    if (session.actualDurationMs > 0) {
      final actualEnd =
          start.add(Duration(milliseconds: session.actualDurationMs));
      if (actualEnd.isAfter(effectiveEnd)) effectiveEnd = actualEnd;
    }
    return _overlapMs(start, effectiveEnd, windowStart, windowEnd);
  }
  // Legacy record that happened (actualDurationMs > 0) but never stored
  // an endTime: its interval is [startTime, startTime + actualDurationMs].
  if (session.actualDurationMs > 0) {
    final effectiveEnd =
        start.add(Duration(milliseconds: session.actualDurationMs));
    return _overlapMs(start, effectiveEnd, windowStart, windowEnd);
  }
  return 0;
}

/// Study time (in milliseconds) inside `[windowStart, windowEnd)` combining
/// sessions and attempts without double counting.
///
/// [creditedStudyMsInWindow] decides each session's share. Attempt time
/// only counts where it is not already inside a session that happened:
/// an attempt covers `[timestamp - timeSpentMs, timestamp]`, and only the
/// part of that interval outside every studied session interval is added.
/// Recorded session duration wins over attempt time - the timer is the
/// authoritative measure, per-question precision stays in the attempt data.
///
/// A session that never happened (booked/planned, cancelled) absorbs
/// nothing, so inline practice without a session is not lost. Both sources
/// are clipped to the window, so day and week totals partition the same way
/// as [creditedStudyMsInWindow] alone.
int combinedStudyMs({
  required Iterable<Session> sessions,
  required Iterable<StudentAttempt> attempts,
  required DateTime windowStart,
  required DateTime windowEnd,
  required DateTime now,
}) {
  final windowStartMs = windowStart.millisecondsSinceEpoch;
  final windowEndMs = windowEnd.millisecondsSinceEpoch;
  var totalMs = 0;

  final covered = <({int start, int end})>[];
  for (final s in sessions) {
    totalMs += creditedStudyMsInWindow(s, windowStart, windowEnd, now);
    final interval = _studiedIntervalMs(s, now);
    if (interval == null) continue;
    final from =
        interval.start > windowStartMs ? interval.start : windowStartMs;
    final to = interval.end < windowEndMs ? interval.end : windowEndMs;
    if (to > from) covered.add((start: from, end: to));
  }

  covered.sort((a, b) => a.start.compareTo(b.start));
  final merged = <({int start, int end})>[];
  for (final c in covered) {
    if (merged.isNotEmpty && c.start <= merged.last.end) {
      if (c.end > merged.last.end) {
        merged[merged.length - 1] = (start: merged.last.start, end: c.end);
      }
    } else {
      merged.add(c);
    }
  }

  for (final a in attempts) {
    final attemptEnd = a.timestamp.millisecondsSinceEpoch;
    var attemptStart = attemptEnd - a.timeSpentMs;
    if (attemptStart < windowStartMs) attemptStart = windowStartMs;
    final end = attemptEnd < windowEndMs ? attemptEnd : windowEndMs;
    if (end <= attemptStart) continue;
    totalMs += _uncoveredMs(attemptStart, end, merged);
  }
  return totalMs;
}

/// The interval [session] was actually being studied as of [now], or null
/// when it never happened. Mirrors the interval whose window overlap
/// [creditedStudyMsInWindow] credits.
({int start, int end})? _studiedIntervalMs(Session s, DateTime now) {
  if (!sessionWasStudied(s)) return null;
  final start = s.startTime;
  DateTime? end;
  final endTime = s.endTime;
  if (endTime != null) {
    if (endTime.isAfter(start)) {
      end = endTime;
    } else if (s.actualDurationMs > 0) {
      end = start.add(Duration(milliseconds: s.actualDurationMs));
    }
  } else if (s.status == SessionStatus.inProgress) {
    end = now;
    // Same cap as [creditedStudyMsInWindow]: a running timer cannot claim
    // more than its planned duration, so attempt time inside the dead
    // wall-clock tail is not treated as already covered (#3483).
    final planned = s.plannedDuration;
    if (planned != null) {
      final capEnd = start.add(planned);
      if (end.isAfter(capEnd)) end = capEnd;
    }
    if (s.actualDurationMs > 0) {
      final actualEnd = start.add(Duration(milliseconds: s.actualDurationMs));
      if (actualEnd.isAfter(end)) end = actualEnd;
    }
  } else if (s.actualDurationMs > 0) {
    end = start.add(Duration(milliseconds: s.actualDurationMs));
  }
  if (end == null) return null;
  return (start: start.millisecondsSinceEpoch, end: end.millisecondsSinceEpoch);
}

/// Milliseconds of `[start, end)` not covered by [covered], which must be
/// sorted by start and non-overlapping.
int _uncoveredMs(
  int start,
  int end,
  List<({int start, int end})> covered,
) {
  var cursor = start;
  var total = 0;
  // First interval that could still cover part of [start, end).
  var lo = 0;
  var hi = covered.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (covered[mid].end <= start) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  for (var i = lo; i < covered.length && covered[i].start < end; i++) {
    final c = covered[i];
    if (c.start > cursor) total += c.start - cursor;
    if (c.end > cursor) cursor = c.end;
    if (cursor >= end) break;
  }
  if (cursor < end) total += end - cursor;
  return total;
}

int _overlapMs(
  DateTime start,
  DateTime end,
  DateTime windowStart,
  DateTime windowEnd,
) {
  final overlapStart = start.isAfter(windowStart) ? start : windowStart;
  final overlapEnd = end.isBefore(windowEnd) ? end : windowEnd;
  if (!overlapEnd.isAfter(overlapStart)) return 0;
  return overlapEnd.difference(overlapStart).inMilliseconds;
}
