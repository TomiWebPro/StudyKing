import 'package:studyking/core/data/models/session_model.dart';

/// Longest a timer session can run: the focus timer's ceiling. Bounds the
/// credited time of a running session that never recorded a planned
/// duration.
const Duration maxTimerSessionDuration = Duration(minutes: 180);

/// Study time (in milliseconds) credited to [session] as of [now].
///
/// Canonical rule shared by session-history dismissal, the lesson query
/// totals and the session-repository folds (#2562, architect-marker:
/// canonical-study-time). Do not re-derive it at a call site:
///
/// - A recorded [Session.actualDurationMs] wins: the timer measured it.
/// - A cancelled session credits nothing: a missed lesson is not study
///   time, even though dismissal writes an [Session.endTime].
/// - An ended session without a recorded duration credits its wall-clock
///   span (legacy rows), never a negative amount.
/// - A running session credits the elapsed time, capped at its planned
///   duration ([maxTimerSessionDuration] when none was recorded): the
///   timer would have stopped at the cap.
/// - A booked/planned lesson that never started credits nothing: planned
///   minutes are not studied minutes.
int creditedStudyDurationMs(Session session, DateTime now) {
  if (session.actualDurationMs > 0) return session.actualDurationMs;
  if (session.status == SessionStatus.cancelled) return 0;
  final endTime = session.endTime;
  if (endTime != null) {
    final spanMs = endTime.difference(session.startTime).inMilliseconds;
    return spanMs < 0 ? 0 : spanMs;
  }
  if (session.status == SessionStatus.inProgress) {
    final elapsedMs = now.difference(session.startTime).inMilliseconds;
    if (elapsedMs <= 0) return 0;
    final capMs =
        (session.plannedDuration ?? maxTimerSessionDuration).inMilliseconds;
    return elapsedMs > capMs ? capMs : elapsedMs;
  }
  return 0;
}
