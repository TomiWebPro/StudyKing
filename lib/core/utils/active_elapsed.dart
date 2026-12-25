import 'package:studyking/core/utils/clock.dart';

/// The single definition of "study time": active elapsed time, with paused
/// periods folded out.
///
/// Study time only accumulates while the student is actually in the app and
/// working. Suspended/backgrounded time is folded out by pausing the
/// measurement when the app leaves the foreground (paused/inactive/hidden)
/// and resuming it when the app returns (resumed) — never by subtracting an
/// after-the-fact wall-clock guess.
///
/// Focus (StudyTimerService), practice (PracticeSessionService) and tutor
/// (TutorService) measure through this class, so the products can never
/// ship different definitions of a study minute
/// (canonical-suspended-study-time redirect, #2451).
class ActiveElapsed {
  ActiveElapsed({Clock? clock}) : _clock = clock ?? SystemClock();

  final Clock _clock;
  Duration _accumulated = Duration.zero;
  Duration _highWater = Duration.zero;
  DateTime? _segmentStart;
  bool _hasStarted = false;

  /// Whether a measurement was ever started (paused or running).
  bool get hasStarted => _hasStarted;

  /// Whether time is currently being accumulated.
  bool get isRunning => _segmentStart != null;

  /// Active time so far: folded segments plus the running one. Monotonic
  /// within a measurement: a clock that went backwards never reduces the
  /// measured total (#1450).
  Duration get elapsed {
    final segmentStart = _segmentStart;
    final value = segmentStart == null
        ? _accumulated
        : _accumulated + _clock.now().difference(segmentStart);
    if (value > _highWater) _highWater = value;
    return _highWater;
  }

  /// Starts a fresh measurement at the current clock time, optionally
  /// seeded with [from] (e.g. restoring a failed completion).
  void start({Duration from = Duration.zero}) {
    _accumulated = from;
    _highWater = from;
    _segmentStart = _clock.now();
    _hasStarted = true;
  }

  /// Folds the running segment into the total. Idempotent; a clock that
  /// went backwards folds nothing rather than a negative duration.
  void pause() {
    final segmentStart = _segmentStart;
    if (segmentStart == null) return;
    final now = _clock.now();
    if (now.isAfter(segmentStart)) {
      _accumulated += now.difference(segmentStart);
    }
    _segmentStart = null;
  }

  /// Continues accumulating from now. Idempotent (no double segment).
  void resume() {
    if (!_hasStarted) {
      start();
      return;
    }
    _segmentStart ??= _clock.now();
  }

  /// Explicitly credits [duration] of known-active time (e.g. a tick gap the
  /// timer missed while the app stayed in the foreground). Never call this
  /// for suspended time: that is exactly what pausing exists to exclude.
  void credit(Duration duration) {
    if (duration <= Duration.zero) return;
    final wasRunning = isRunning;
    // Fold the running segment first so crediting never drops it.
    pause();
    _accumulated += duration;
    _hasStarted = true;
    if (wasRunning) resume();
  }

  /// Pauses and returns the final active total.
  Duration stop() {
    pause();
    return _accumulated;
  }

  /// Clears the measurement (a new session starts from zero).
  void reset() {
    _accumulated = Duration.zero;
    _highWater = Duration.zero;
    _segmentStart = null;
    _hasStarted = false;
  }
}
