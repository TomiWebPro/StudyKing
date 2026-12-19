import 'package:studyking/core/data/models/session_model.dart';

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
