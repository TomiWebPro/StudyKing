import 'dart:async';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/study_utils.dart';

class StudyTimerService {
  static final Logger _logger = const Logger('StudyTimerService');
  final SessionRepository _repository;
  final NotificationService? _notificationService;
  final Clock _clock;
  /// Explicit student id for tests/embeddable callers; production resolves
  /// the current profile from [StudentIdService.shared] (same pattern as
  /// `PlannerService.fixedStudentId`).
  final String? fixedStudentId;
  Timer? _timer;
  Session? _currentSession;
  int _elapsedMs = 0;
  bool _isPaused = false;
  Future<Result<Session>>? _completingFuture;
  Future<Result<Session>>? _cancellingFuture;
  final List<void Function(Session)> _onSessionComplete = [];
  final List<void Function(int elapsedMs)> _onTick = [];
  DateTime? _lastTickTime;

  StudyTimerService({
    required SessionRepository repository,
    NotificationService? notificationService,
    Clock? clock,
    this.fixedStudentId,
  })  : _repository = repository,
        _notificationService = notificationService,
        _clock = clock ?? SystemClock();

  /// The profile whose sessions this timer reads and writes. Every
  /// per-student repository read is scoped to it (#2876).
  String get studentId =>
      fixedStudentId ?? (StudentIdService.shared.getStudentId().data ?? '');

  SessionRepository get repository => _repository;
  Session? get currentSession => _currentSession;
  int get elapsedMs => _elapsedMs;
  int get elapsedSeconds => _elapsedMs ~/ msPerSecond;
  bool get isPaused => _isPaused;
  bool get hasActiveSession => _currentSession != null;

  void addOnSessionComplete(void Function(Session) callback) {
    _onSessionComplete.add(callback);
  }

  void removeOnSessionComplete(void Function(Session) callback) {
    _onSessionComplete.remove(callback);
  }

  void addOnTick(void Function(int elapsedMs) callback) {
    _onTick.add(callback);
  }

  void removeOnTick(void Function(int elapsedMs) callback) {
    _onTick.remove(callback);
  }

  Result<void> reconcileElapsedMs(int expectedMs) {
    if (!hasActiveSession || _isPaused) return Result.success(null);
    // A backwards clock jump computes a negative gap; never let it drive
    // elapsed time negative (#1450).
    if (expectedMs > 0) _elapsedMs += expectedMs;
    // Reset the tick clock so the next periodic tick measures only
    // post-reconcile time. Without this, `_lastTickTime` still points
    // at the tick before the (suspended) background period and the
    // next tick re-adds up to 5 s of the gap already counted here.
    _lastTickTime = _clock.now();
    final plannedSeconds = (_currentSession!.plannedDurationMinutes ?? 25) * 60;
    if (_elapsedMs ~/ msPerSecond >= plannedSeconds) {
      _timer?.cancel();
      _completeInBackground();
    }
    return Result.success(null);
  }

  Future<Result<int>> getDailyCapMinutes() async {
    try {
      return Result.success(SettingsService.getDailyCapMinutes());
    } catch (e) {
      _logger.w('Failed to get daily cap minutes', e);
      return Result.failure(e.toString());
    }
  }

  /// Minutes already committed to today's planned (not yet completed)
  /// sessions — booked lessons count against the cap before they happen,
  /// not only once their actual minutes land (#814). Completed/ended
  /// sessions are excluded: their actual minutes already count via
  /// [SessionRepository.getTodayStats] and must not be double-counted.
  Future<Result<int>> _todayPlannedMinutes() async {
    final todayResult = await _repository.getByDate(studentId, _clock.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    var total = 0;
    for (final s in todayResult.data ?? const <Session>[]) {
      if (s.completed || s.endTime != null) continue;
      total += s.plannedDurationMinutes ?? 0;
    }
    return Result.success(total);
  }

  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async {
    try {
      final capResult = await getDailyCapMinutes();
      if (capResult.isFailure) return Result.failure(capResult.error);
      final capMinutes = capResult.data!;
      if (capMinutes <= 0) return Result.success(false);
      // Daily cap counts all study time: explicit all-types (type: null, #2686).
      final todayStatsResult = await _repository.getTodayStats(studentId: studentId, type: null);
      if (todayStatsResult.isFailure) return Result.failure(todayStatsResult.error);
      final todayMinutes = (todayStatsResult.data!['totalMs'] as int? ?? 0) ~/ msPerMinute;
      final plannedResult = await _todayPlannedMinutes();
      if (plannedResult.isFailure) return Result.failure(plannedResult.error);
      final plannedMinutes = plannedResult.data!;
      return Result.success(
        (todayMinutes + plannedMinutes + additionalMinutes) > capMinutes,
      );
    } catch (e) {
      _logger.w('Failed to check daily cap', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> isDailyCapExceededMidSession() async {
    try {
      final capResult = await getDailyCapMinutes();
      if (capResult.isFailure) return Result.failure(capResult.error);
      final capMinutes = capResult.data!;
      if (capMinutes <= 0) return Result.success(false);
      // Daily cap counts all study time: explicit all-types (type: null, #2686).
      final todayStatsResult = await _repository.getTodayStats(studentId: studentId, type: null);
      if (todayStatsResult.isFailure) return Result.failure(todayStatsResult.error);
      final totalMs = (todayStatsResult.data!['totalMs'] as int? ?? 0);
      // getTodayStats sums actualDurationMs of persisted sessions; the
      // in-progress session is persisted with actualDurationMs == 0 at
      // startSession, so totalMs already excludes its live elapsed time.
      // Add the current session's elapsed time (mirrors isDailyCapReached's
      // `todayMinutes + additionalMinutes`) instead of subtracting it, which
      // double-removes it and delays the daily-limit dialog.
      final withCurrent = totalMs + _elapsedMs;
      return Result.success((withCurrent ~/ msPerMinute) >= capMinutes);
    } catch (e) {
      _logger.w('Failed to check mid-session cap', e);
      return Result.failure(e.toString());
    }
  }

  /// Remaining daily-cap minutes, or `null` when no daily cap is
  /// configured (cap <= 0) (#1457). The remaining value can be negative
  /// when the student is already over the cap; `null` keeps "cap
  /// disabled" distinguishable from that.
  Future<Result<int?>> getRemainingDailyCapMinutes() async {
    try {
      final capResult = await getDailyCapMinutes();
      if (capResult.isFailure) return Result.failure(capResult.error);
      final capMinutes = capResult.data!;
      if (capMinutes <= 0) return Result.success(null);
      // Daily cap counts all study time: explicit all-types (type: null, #2686).
      final todayStatsResult = await _repository.getTodayStats(studentId: studentId, type: null);
      if (todayStatsResult.isFailure) return Result.failure(todayStatsResult.error);
      final todayMinutes = (todayStatsResult.data!['totalMs'] as int? ?? 0) ~/ msPerMinute;
      final plannedResult = await _todayPlannedMinutes();
      if (plannedResult.isFailure) return Result.failure(plannedResult.error);
      return Result.success(capMinutes - todayMinutes - plannedResult.data!);
    } catch (e) {
      _logger.w('Failed to get remaining daily cap minutes', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) async {
    try {
      if (_currentSession != null) {
        final c = await cancelSession();
        if (c.isFailure) {
          _logger.w('Failed to cancel previous session', c.error);
          return Result.failure(c.error);
        }
      }

      final now = _clock.now();
      _currentSession = Session(
        id: '${type.name}_${now.millisecondsSinceEpoch}_${plannedDurationMinutes}m',
        studentId: studentId ?? '',
        subjectId: subjectId,
        topicId: topicId,
        type: type,
        startTime: now,
        plannedDurationMinutes: plannedDurationMinutes,
        // Persist as in-progress (not the planned default) so repository
        // reads can tell a running session from a merely booked lesson:
        // getTodayDurationMs counts its elapsed time toward today, and
        // stale-session finalization can find it if the app dies mid-run.
        status: SessionStatus.inProgress,
      );

      _elapsedMs = 0;
      _isPaused = false;
      _startTimer();

      final saveResult =
          await _repository.save(_currentSession!.id, _currentSession!);
      if (saveResult.isFailure) {
        _logger.w('Failed to persist started session', saveResult.error);
        return Result.failure(saveResult.error);
      }
      _logger.i('Session started: ${_currentSession!.id} type: ${type.name}');
      return Result.success(_currentSession!);
    } catch (e) {
      _logger.w('Failed to start session: $e');
      return Result.failure('StudyTimerService.startSession: $e');
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _lastTickTime = _clock.now();
    _timer = Timer.periodic(Timeouts.second, (_) {
      final now = _clock.now();
      final diff = _lastTickTime != null ? now.difference(_lastTickTime!).inMilliseconds : msPerSecond;
      _lastTickTime = now;

      if (!_isPaused) {
        // Account the true elapsed time: a stalled event loop delivers one
        // late tick, not a burst of missed ones, so clamping would silently
        // lose the surplus forever. A backwards clock jump (diff < 0) must
        // never increase elapsed time (#1450).
        if (diff > 0) _elapsedMs += diff;

        for (final cb in _onTick) {
          cb(_elapsedMs);
        }

        final tickSession = _currentSession;
        if (tickSession != null &&
            _completingFuture == null &&
            tickSession.plannedDurationMinutes != null &&
            _elapsedMs ~/ msPerSecond >= tickSession.plannedDurationMinutes! * 60) {
          _timer?.cancel();
          _completeInBackground();
        }
      }
    });
  }

  Result<void> pauseSession() {
    if (_currentSession == null) return Result.success(null);
    _isPaused = true;
    _lastTickTime = null;
    _logger.i('Session paused');
    return Result.success(null);
  }

  Result<void> resumeSession() {
    if (_currentSession == null) return Result.success(null);
    _isPaused = false;
    _lastTickTime = _clock.now();
    _logger.i('Session resumed');
    return Result.success(null);
  }

  /// Completes the active session exactly once, however many callers
  /// race here (timer tick, reconcile, UI button).
  ///
  /// Overlapping calls coalesce onto the single in-flight future:
  /// the session is persisted once and every caller observes the same
  /// [Result] instead of the later call crashing on a null
  /// `_currentSession` after the first call cleared it. The in-flight
  /// guard is cleared when that future settles, so a later retry
  /// after a failed save starts a fresh completion.
  Future<Result<Session>> completeSession() {
    // A cancellation already owns the session: join it instead of
    // persisting a second copy of the same session (#2012).
    final cancelling = _cancellingFuture;
    if (cancelling != null) return cancelling;
    final inFlight = _completingFuture;
    if (inFlight != null) return inFlight;
    if (_currentSession == null) {
      return Future<Result<Session>>.value(
        Result.failure('No_active_session'),
      );
    }
    late final Future<Result<Session>> future;
    future = _completeSession().whenComplete(() {
      if (identical(_completingFuture, future)) {
        _completingFuture = null;
      }
    });
    _completingFuture = future;
    return future;
  }

  /// Fire-and-forget completion for timer-driven paths: the [Result]
  /// is handled (logged on failure, when [_completeSession] has
  /// already restored the active session for retry) instead of being
  /// dropped, and a thrown error can never surface unhandled.
  void _completeInBackground() {
    unawaited(
      completeSession()
          .then((result) {
            if (result.isFailure) {
              _logger.w(
                'Automatic session completion failed; session restored for retry',
                result.error,
              );
            }
          })
          .catchError((Object e) {
            _logger.w('Automatic session completion threw', e);
          }),
    );
  }

  /// Restores the pre-transition state after a failed save (complete or
  /// cancel) and restarts the tick timer, so the session is retryable
  /// instead of stuck (timer cancelled, record already mutated).
  void _restoreAfterFailedSave(
    Session session,
    int elapsedMs,
    bool isPaused,
    Session mutatedSession,
  ) {
    // A newer session may have replaced this one while the save was
    // in flight; never clobber it with the stale snapshot.
    if (!identical(_currentSession, mutatedSession)) return;
    _currentSession = session;
    _elapsedMs = elapsedMs;
    _isPaused = isPaused;
    _startTimer();
  }

  Future<Result<Session>> _completeSession() async {
    final previousSession = _currentSession!;
    final previousElapsedMs = _elapsedMs;
    final previousIsPaused = _isPaused;

    _timer?.cancel();
    final now = _clock.now();
    final completingSession = previousSession.copyWith(
      endTime: now,
      actualDurationMs: _elapsedMs,
      completed: true,
      status: SessionStatus.completed,
    );
    _currentSession = completingSession;

    final Result<void> saveResult;
    try {
      saveResult = await _repository.save(
        completingSession.id,
        completingSession,
      );
    } catch (e) {
      _logger.w('Failed to persist completed session', e);
      _restoreAfterFailedSave(
        previousSession,
        previousElapsedMs,
        previousIsPaused,
        completingSession,
      );
      return Result.failure(e.toString());
    }
    if (saveResult.isFailure) {
      _logger.w('Failed to persist completed session', saveResult.error);
      _restoreAfterFailedSave(
        previousSession,
        previousElapsedMs,
        previousIsPaused,
        completingSession,
      );
      return Result.failure(saveResult.error);
    }

    final completed = completingSession;
    final elapsedMs = completingSession.actualDurationMs;
    if (identical(_currentSession, completingSession)) {
      _currentSession = null;
      _elapsedMs = 0;
      _isPaused = false;
    }

    // Sub-minute completions are not announced: the localized
    // body only carries whole minutes, so anything shorter would
    // render as "0 minutes".
    if (elapsedMs >= msPerMinute) {
      final notifResult = await _notificationService?.showSessionComplete(
        id: _clock.now().millisecondsSinceEpoch.remainder(100000),
        minutes: elapsedMs ~/ msPerMinute,
      );
      if (notifResult?.isFailure ?? true) {
        _logger.w('Failed to show session complete notification');
      }
    }

    for (final cb in _onSessionComplete) {
      cb(completed);
    }

    _logger.i('Session completed: ${completed.id}');
    return Result.success(completed);
  }

  /// Cancels the active session exactly once, however many callers race
  /// here (double-tapped End button, exit dialog, start of a new session).
  ///
  /// Overlapping calls coalesce onto one in-flight future, mirroring
  /// [completeSession]. A completion already in flight owns the session,
  /// so cancel joins it rather than racing a second save on the same key.
  /// The guard is cleared when the future settles, so a failed save can
  /// be retried.
  Future<Result<Session>> cancelSession() {
    final inFlight = _cancellingFuture;
    if (inFlight != null) return inFlight;
    final completing = _completingFuture;
    if (completing != null) return completing;
    if (_currentSession == null) {
      return Future<Result<Session>>.value(
        Result.failure('No_active_session'),
      );
    }
    late final Future<Result<Session>> future;
    future = _cancelSession().whenComplete(() {
      if (identical(_cancellingFuture, future)) {
        _cancellingFuture = null;
      }
    });
    _cancellingFuture = future;
    return future;
  }

  Future<Result<Session>> _cancelSession() async {
    // Capture the session before awaiting: never dereference
    // `_currentSession!` after the save, it may already be cleared.
    final session = _currentSession;
    if (session == null) {
      return Result.failure('No_active_session');
    }

    final previousElapsedMs = _elapsedMs;
    final previousIsPaused = _isPaused;

    _timer?.cancel();
    final now = _clock.now();
    final cancelled = session.copyWith(
      endTime: now,
      actualDurationMs: _elapsedMs,
      completed: false,
      status: SessionStatus.cancelled,
    );
    _currentSession = cancelled;

    final Result<void> saveResult;
    try {
      saveResult = await _repository.save(cancelled.id, cancelled);
    } catch (e) {
      _logger.w('Failed to persist cancelled session', e);
      _restoreAfterFailedSave(
        session,
        previousElapsedMs,
        previousIsPaused,
        cancelled,
      );
      return Result.failure(e.toString());
    }
    if (saveResult.isFailure) {
      _logger.w('Failed to persist cancelled session', saveResult.error);
      _restoreAfterFailedSave(
        session,
        previousElapsedMs,
        previousIsPaused,
        cancelled,
      );
      return Result.failure(saveResult.error);
    }

    // A newer session may have replaced this one while the save was in
    // flight; never clobber it with the stale snapshot.
    if (identical(_currentSession, cancelled)) {
      _currentSession = null;
      _elapsedMs = 0;
      _isPaused = false;
    }

    _logger.i('Session cancelled: ${cancelled.id}');
    return Result.success(cancelled);
  }

  Future<Result<int>> getTodayDurationMs() async {
    try {
      final result = await _repository.getTodayDurationMs(studentId);
      if (result.isFailure) {
        _logger.w('getTodayDurationMs failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? 0);
    } catch (e) {
      _logger.w('getTodayDurationMs failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Weekly duration for [type], or all types when [type] is null.
  /// Required with no default so callers state their type explicitly
  /// (#2686, canonical-study-time redirect).
  Future<Result<int>> getWeeklyDurationMs({required SessionType? type}) async {
    try {
      final result = await _repository.getWeeklyDurationMs(studentId: studentId, type: type);
      if (result.isFailure) {
        _logger.w('getWeeklyDurationMs failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? 0);
    } catch (e) {
      _logger.w('getWeeklyDurationMs failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<int>> getTodaySessionCount() async {
    try {
      final result = await _repository.getTodaySessionCount(studentId);
      if (result.isFailure) {
        _logger.w('getTodaySessionCount failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? 0);
    } catch (e) {
      _logger.w('getTodaySessionCount failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<int>> getTodayCompletedSessionCount() async {
    try {
      final result = await _repository.getTodayCompletedSessionCount(studentId);
      if (result.isFailure) {
        _logger.w('getTodayCompletedSessionCount failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? 0);
    } catch (e) {
      _logger.w('getTodayCompletedSessionCount failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Today's stats for [type], or all types when [type] is null.
  /// Required with no default so callers state their type explicitly
  /// (#2686, canonical-study-time redirect).
  Future<Result<Map<String, dynamic>>> getTodayStats(
      {required SessionType? type}) async {
    try {
      final result = await _repository.getTodayStats(studentId: studentId, type: type);
      if (result.isFailure) {
        _logger.w('getTodayStats failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? {});
    } catch (e) {
      _logger.w('getTodayStats failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Session>>> getRecentSessions({int limit = 10}) async {
    try {
      final allResult = await _repository.getAll();
      if (allResult.isFailure) {
        _logger.w('getRecentSessions failed', allResult.error);
        return Result.failure(allResult.error);
      }
      final all = allResult.data ?? [];
      return Result.success(all.take(limit).toList());
    } catch (e) {
      _logger.w('getRecentSessions failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> dispose() async {
    try {
      _timer?.cancel();
      _timer = null;
      return Result.success(null);
    } catch (e) {
      _logger.w('dispose failed', e);
      return Result.failure(e.toString());
    }
  }
}
