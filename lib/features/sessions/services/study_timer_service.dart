import 'dart:async';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/active_elapsed.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/study_time.dart';
import 'package:studyking/core/utils/time_utils.dart';

class StudyTimerService {
  static final Logger _logger = const Logger('StudyTimerService');
  final SessionRepository _repository;
  final NotificationService? _notificationService;
  final Clock _clock;
  final StudentIdService? _studentIdService;
  /// Explicit student id for tests/embeddable callers; production resolves
  /// the current profile from [StudentIdService.shared] (same pattern as
  /// `PlannerService.fixedStudentId`).
  final String? fixedStudentId;
  Timer? _timer;
  Session? _currentSession;
  /// Canonical active-elapsed measurement: suspended/background time is
  /// folded out by pausing at the lifecycle boundary, never guessed back
  /// from wall-clock deltas (canonical-suspended-study-time, #2451).
  late final ActiveElapsed _activeElapsed;
  /// Explicit pause (student pressed Pause, or automatic completion gave
  /// up and left the session for a manual retry). Never cleared by an app
  /// lifecycle event (#204).
  bool _isPaused = false;
  /// Pause caused by the app leaving the foreground. Tracked separately so
  /// returning to the foreground cannot silently clear a student's pause.
  bool _lifecyclePaused = false;
  Future<Result<Session>>? _completingFuture;
  Future<void> _pendingPersist = Future<void>.value();
  bool _hasPendingPersist = false;
  Future<Result<Session>>? _cancellingFuture;
  /// Bounded backoff retry for a failed automatic completion (#2253):
  /// re-arming the tick timer instead would retry the save once per second
  /// forever while the repository keeps failing.
  Timer? _autoCompleteRetryTimer;
  int _autoCompleteFailures = 0;
  static const int _maxAutoCompleteRetries = 3;
  /// Daily study cap in minutes injected from the typed settings state
  /// (0 = no limit). A callback so a settings change applies immediately.
  final int Function() _dailyCapMinutes;
  final List<void Function(Session)> _onSessionComplete = [];
  final List<void Function(int elapsedMs)> _onTick = [];
  final List<void Function()> _onChange = [];

  StudyTimerService({
    required SessionRepository repository,
    NotificationService? notificationService,
    Clock? clock,
    StudentIdService? studentIdService,
    this.fixedStudentId,
    int Function()? dailyCapMinutes,
  })  : _repository = repository,
        _notificationService = notificationService,
        _clock = clock ?? SystemClock(),
        _studentIdService = studentIdService,
        _dailyCapMinutes = dailyCapMinutes ?? (() => 0) {
    _activeElapsed = ActiveElapsed(clock: _clock);
  }

  /// The profile whose sessions this timer reads and writes. Every
  /// per-student repository read is scoped to it (#2876).
  String get studentId =>
      fixedStudentId ?? (StudentIdService.shared.getStudentId().data ?? '');

  SessionRepository get repository => _repository;
  Session? get currentSession => _currentSession;
  int get elapsedMs => _activeElapsed.elapsed.inMilliseconds;
  int get elapsedSeconds => _activeElapsed.elapsed.inSeconds;
  bool get isPaused => _isPaused || _lifecyclePaused;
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

  /// Calls [callback] when a session starts, rests, goes on or is over, so
  /// nobody has to notice that a tick did not come.
  void addOnChange(void Function() callback) => _onChange.add(callback);

  void removeOnChange(void Function() callback) => _onChange.remove(callback);

  void _tellChange() {
    for (final callback in [..._onChange]) {
      callback();
    }
  }

  /// Credits [expectedMs] of foreground-active time the periodic tick could
  /// not observe (e.g. a long frame).
  ///
  /// Returns `true` in [Result.data] when the credit reached the planned
  /// duration and completion was started, so callers know they must not
  /// complete the session again for the same boundary.
  ///
  /// Suspended time must never reach here: leaving the foreground pauses the
  /// measurement through the app-lifecycle observer instead of letting it
  /// accrue and reconciling it afterwards. A backwards clock jump cannot
  /// drive elapsed time negative: [ActiveElapsed.credit] ignores
  /// non-positive durations (#1450).
  Result<bool> reconcileElapsedMs(int expectedMs) {
    if (!hasActiveSession || isPaused) return Result.success(false);
    // Never credit time beyond the planned duration: the gap is added on
    // top of time already elapsed, so clamp against what remains of the
    // plan, not the full plan (#1601). A session already at/over its plan
    // credits nothing more and falls through to the completion check.
    final plannedMs =
        (_currentSession!.plannedDurationMinutes ?? 25) * msPerMinute;
    final remainingMs = plannedMs - _activeElapsed.elapsed.inMilliseconds;
    if (remainingMs > 0) {
      _activeElapsed.credit(
        Duration(milliseconds: expectedMs.clamp(0, remainingMs).toInt()),
      );
    }
    final plannedSeconds = (_currentSession!.plannedDurationMinutes ?? 25) * 60;
    if (_activeElapsed.elapsed.inSeconds >= plannedSeconds) {
      _timer?.cancel();
      _completeInBackground();
      return Result.success(true);
    }
    return Result.success(false);
  }

  Future<Result<int>> getDailyCapMinutes() async {
    try {
      return Result.success(_dailyCapMinutes());
    } catch (e) {
      _logger.w('Failed to get daily cap minutes', e);
      return Result.failure(e.toString());
    }
  }

  /// Minutes already committed to today's planned (not yet started)
  /// sessions — booked lessons count against the cap before they happen,
  /// not only once their actual minutes land (#814).
  ///
  /// Only `status == planned` sessions that have not actually happened
  /// count (#1458): a completed/ended session's actual minutes already
  /// count via [SessionRepository.getTodayDurationMs], and a *running*
  /// session is also already inside it (counted up to now), so counting
  /// its planned minutes here would double-count it. Legacy rows that
  /// really happened but kept the default `planned` status are excluded by
  /// the canonical [SessionRepository.sessionActuallyHappened] predicate.
  Future<Result<int>> _todayPlannedMinutes() async {
    final todayResult = await _repository.getByDate(studentId, _clock.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    var total = 0;
    for (final s in todayResult.data ?? const <Session>[]) {
      if (s.status != SessionStatus.planned) continue;
      if (SessionRepository.sessionActuallyHappened(s)) continue;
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
      // Canonical today total: split at midnight and includes a running
      // session up to now (#1458). getTodayStats attributes whole sessions
      // to their start day instead.
      final todayResult = await _repository.getTodayDurationMs(studentId);
      if (todayResult.isFailure) return Result.failure(todayResult.error);
      final todayMinutes = (todayResult.data ?? 0) ~/ msPerMinute;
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

  Future<Result<bool>> isDailyCapExceededMidSession() {
    return isDailyCapExceeded(
      currentSessionElapsed: Duration(milliseconds: elapsedMs),
    );
  }

  /// True when today's study total plus [currentSessionElapsed] reaches the
  /// configured daily cap.
  ///
  /// Focus mode passes its active session elapsed (via
  /// [isDailyCapExceededMidSession]); practice, exam and tutor surfaces track
  /// elapsed themselves and pass it here so the same overwork limit covers
  /// them too (#3945).
  Future<Result<bool>> isDailyCapExceeded({
    Duration currentSessionElapsed = Duration.zero,
  }) async {
    try {
      final capResult = await getDailyCapMinutes();
      if (capResult.isFailure) return Result.failure(capResult.error);
      final capMinutes = capResult.data!;
      if (capMinutes <= 0) return Result.success(false);
      final now = _clock.now();
      // Daily cap counts all study time: explicit all-types (type: null, #2686).
      final todayStatsResult = await _repository.getTodayStats(studentId: studentId, type: null);
      if (todayStatsResult.isFailure) return Result.failure(todayStatsResult.error);
      final totalMs = (todayStatsResult.data!['totalMs'] as int? ?? 0);
      // getTodayStats folds the canonical credited time, so a running
      // session's wall-clock elapsed time (pauses included) is already in
      // totalMs. For the timer's own session, replace that wall-clock credit
      // with the authoritative active elapsed instead of adding on top of it:
      // the old sum counted the running time twice and let a paused session
      // advance the check by wall clock (#3859). Surfaces that track their
      // own elapsed (practice, exam, tutor) pass it explicitly (#3945).
      final running = _currentSession;
      var runningCreditedMs = 0;
      if (running != null && running.startTime.dateOnly == now.dateOnly) {
        runningCreditedMs = creditedStudyDurationMs(running, now);
      }
      final activeMs =
          running == null ? currentSessionElapsed.inMilliseconds : elapsedMs;
      final withCurrent = totalMs - runningCreditedMs + activeMs;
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
      // Same canonical today total as [isDailyCapReached] (#1458).
      final todayResult = await _repository.getTodayDurationMs(studentId);
      if (todayResult.isFailure) return Result.failure(todayResult.error);
      final todayMinutes = (todayResult.data ?? 0) ~/ msPerMinute;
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
      final session = Session(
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

      // Persist first and start ticking only on success: a failed save
      // must not leave a phantom active session with a live timer that
      // the screen renders as running (#618, #642).
      final saveResult = await _repository.save(session.id, session);
      if (saveResult.isFailure) {
        _logger.w('Failed to persist started session', saveResult.error);
        _resetSessionState();
        return Result.failure(saveResult.error);
      }
      // Only this process's running session may be counted up to "now" by
      // the repository; a crashed row left in Hive must not (#1884).
      _repository.registerLiveSession(session.id, at: now);

      _autoCompleteRetryTimer?.cancel();
      _autoCompleteRetryTimer = null;
      _autoCompleteFailures = 0;
      _currentSession = session;
      _activeElapsed.start();
      _isPaused = false;
      _lifecyclePaused = false;
      _startTimer();
      _tellChange();
      _logger.i('Session started: ${session.id} type: ${type.name}');
      return Result.success(session);
    } catch (e) {
      _logger.w('Failed to start session: $e');
      _resetSessionState();
      return Result.failure('StudyTimerService.startSession: $e');
    }
  }

  /// Clears the active-session state and stops every timer. Used when a
  /// session start fails so nothing keeps ticking for a session that was
  /// never persisted (#618, #642).
  void _resetSessionState() {
    _timer?.cancel();
    _timer = null;
    _currentSession = null;
    _activeElapsed.reset();
    _isPaused = false;
    _lifecyclePaused = false;
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(Timeouts.second, (_) {
      if (isPaused) return;
      final elapsedMs = _activeElapsed.elapsed.inMilliseconds;

      for (final cb in _onTick) {
        cb(elapsedMs);
      }

      final tickSession = _currentSession;
      if (tickSession != null &&
          _completingFuture == null &&
          tickSession.plannedDurationMinutes != null &&
          elapsedMs ~/ msPerSecond >= tickSession.plannedDurationMinutes! * 60) {
        _timer?.cancel();
        _completeInBackground();
      }
    });
  }

  Result<void> pauseSession() {
    final session = _currentSession;
    if (session == null) return Result.success(null);
    _isPaused = true;
    // Fold the running segment now: time spent after this call (background)
    // is not study time.
    _activeElapsed.pause();
    // A paused session must not be auto-completed behind the user's back.
    _autoCompleteRetryTimer?.cancel();
    _autoCompleteRetryTimer = null;
    // A paused session is no longer running: persist the studied time and
    // stop counting it up to "now" so the pause gap never counts (#1884).
    _repository.unregisterLiveSession(session.id);
    final paused = session.copyWith(actualDurationMs: elapsedMs);
    _currentSession = paused;
    _persistPausedElapsed(paused);
    _tellChange();
    _logger.i('Session paused');
    return Result.success(null);
  }

  /// Fire-and-forget save of the paused row, serialized behind
  /// [_pendingPersist] so it can never overwrite a later completion or
  /// cancellation of the same session.
  void _persistPausedElapsed(Session paused) {
    _hasPendingPersist = true;
    _pendingPersist = _pendingPersist.then((_) => _savePausedElapsed(paused));
  }

  Future<void> _savePausedElapsed(Session paused) async {
    if (!identical(_currentSession, paused)) return;
    try {
      final saveResult = await _repository.save(paused.id, paused);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to persist paused session elapsed time',
          saveResult.error,
        );
      }
    } catch (e) {
      _logger.w('Failed to persist paused session elapsed time', e);
    }
  }

  Result<void> resumeSession() {
    final session = _currentSession;
    if (session == null) return Result.success(null);
    _isPaused = false;
    // Continue from the studied time only: the live count is
    // `baseElapsedMs + time since resume`, so the pause gap is excluded
    // (#1884).
    _repository.registerLiveSession(
      session.id,
      baseElapsedMs: elapsedMs,
      at: _clock.now(),
    );
    // Do not restart the clock while the app is still in the background:
    // the lifecycle pause owns the measurement until it is lifted.
    if (!_lifecyclePaused) _activeElapsed.resume();
    _tellChange();
    _logger.i('Session resumed');
    return Result.success(null);
  }

  /// Pauses the measurement because the app left the foreground
  /// (paused/inactive/hidden). Tracked apart from [pauseSession] so a
  /// student's explicit pause survives the return to the foreground (#204).
  Result<void> pauseForLifecycle() {
    if (_currentSession == null) return Result.success(null);
    if (_lifecyclePaused) return Result.success(null);
    _lifecyclePaused = true;
    _activeElapsed.pause();
    _tellChange();
    _logger.i('Session paused by lifecycle');
    return Result.success(null);
  }

  /// Lifts the lifecycle pause when the app returns to the foreground.
  /// Resumes the measurement only when no explicit pause is active, so a
  /// student who paused before backgrounding stays paused (#204).
  Result<void> resumeFromLifecycle() {
    if (_currentSession == null) return Result.success(null);
    if (!_lifecyclePaused) return Result.success(null);
    _lifecyclePaused = false;
    if (!_isPaused) _activeElapsed.resume();
    _tellChange();
    _logger.i('Session resumed from lifecycle');
    return Result.success(null);
  }

  /// The newest persisted running focus session for the current student,
  /// if any - the row to re-adopt after a restart.
  ///
  /// Once the app process dies nothing owns a persisted in-progress row:
  /// the in-memory timer is gone but the row still counts as running, and
  /// the 24h stale sweep later zeroes it. The focus timer offers Resume or
  /// Dismiss for this row instead of leaving it to that sweep (#3483).
  Future<Result<Session?>> getRestorableSession() async {
    try {
      final result = await _repository.getActive(studentId);
      if (result.isFailure) {
        _logger.w('getRestorableSession failed', result.error);
        return Result.failure(result.error);
      }
      final restorable = (result.data ?? const <Session>[])
          .where((s) =>
              s.type == SessionType.focus &&
              s.status == SessionStatus.inProgress &&
              s.endTime == null &&
              !s.completed)
          .toList()
        ..sort((a, b) => b.startTime.compareTo(a.startTime));
      return Result.success(restorable.isEmpty ? null : restorable.first);
    } catch (e) {
      _logger.w('getRestorableSession failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Re-adopts a persisted running [session] after a restart.
  ///
  /// The elapsed time is reconciled from [Session.startTime] under the
  /// canonical study-time cap ([maxTimerSessionDuration] when no planned
  /// duration was recorded) and never below an already recorded
  /// [Session.actualDurationMs]. At the cap the session is adopted paused so
  /// the student ends it explicitly instead of the first tick
  /// auto-completing it.
  Future<Result<Session>> adoptSession(Session session) async {
    try {
      if (_currentSession != null) {
        // Restore must never clobber a live session owned by the timer
        // (a second mounted focus screen, or one adopted a moment ago).
        return Result.failure('Session_already_active');
      }
      final now = _clock.now();
      final plannedMs =
          (session.plannedDuration ?? maxTimerSessionDuration).inMilliseconds;
      final elapsedMs = now.difference(session.startTime).inMilliseconds;
      var reconciledMs = elapsedMs <= 0
          ? 0
          : (elapsedMs > plannedMs ? plannedMs : elapsedMs);
      if (session.actualDurationMs > reconciledMs) {
        reconciledMs = session.actualDurationMs;
      }
      _autoCompleteRetryTimer?.cancel();
      _autoCompleteRetryTimer = null;
      _autoCompleteFailures = 0;
      _currentSession = session;
      _activeElapsed.start(from: Duration(milliseconds: reconciledMs));
      _isPaused = reconciledMs >= plannedMs;
      if (isPaused) {
        // At the cap: freeze the measurement so the student ends it
        // explicitly instead of the first tick auto-completing it.
        _activeElapsed.pause();
        _timer?.cancel();
        _timer = null;
      } else {
        _startTimer();
      }
      _logger.i('Adopted persisted session: ${session.id}');
      return Result.success(session);
    } catch (e) {
      _logger.w('Failed to adopt persisted session', e);
      return Result.failure(e.toString());
    }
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
              _scheduleAutoCompleteRetry();
            } else {
              _autoCompleteFailures = 0;
            }
          })
          .catchError((Object e) {
            _logger.w('Automatic session completion threw', e);
            _scheduleAutoCompleteRetry();
          }),
    );
  }

  /// Retries a failed automatic completion with exponential backoff
  /// instead of re-arming the tick timer: the tick would fire again
  /// immediately (elapsed already >= planned) and hammer the save once per
  /// second forever while the repository keeps failing (#2253).
  ///
  /// After [_maxAutoCompleteRetries] attempts the session stays restored
  /// and paused at its planned duration, so the user can retry manually
  /// (End button or resume) instead of the service spinning silently.
  void _scheduleAutoCompleteRetry() {
    if (_autoCompleteFailures >= _maxAutoCompleteRetries) {
      _logger.w(
        'Automatic session completion failed $_maxAutoCompleteRetries times; '
        'leaving the session paused for a manual retry',
      );
      if (_currentSession != null) {
        _isPaused = true;
        // Pausing the flag alone would leave the measurement running: with
        // no tick timer, elapsed would keep growing until the manual retry
        // persisted the inflated duration (#204 gate-3).
        _activeElapsed.pause();
      }
      return;
    }
    _autoCompleteFailures++;
    final delay = Timeouts.second * (1 << _autoCompleteFailures);
    _autoCompleteRetryTimer?.cancel();
    _autoCompleteRetryTimer = Timer(delay, () {
      _autoCompleteRetryTimer = null;
      if (_currentSession == null || _completingFuture != null) return;
      _completeInBackground();
    });
  }

  /// Restores the pre-transition state after a failed save (complete or
  /// cancel), so the session is retryable instead of stuck (record already
  /// mutated). The tick timer is only restarted when the planned
  /// duration has not been reached yet: re-arming it at the planned
  /// duration would immediately retry the failed completion once per
  /// second (#2253) instead of the bounded backoff in
  /// [_scheduleAutoCompleteRetry].
  void _restoreAfterFailedSave(
    Session session,
    int elapsedMs,
    bool userPaused,
    Session mutatedSession,
  ) {
    // A newer session may have replaced this one while the save was
    // in flight; never clobber it with the stale snapshot.
    if (!identical(_currentSession, mutatedSession)) return;
    _currentSession = session;
    _activeElapsed.start(from: Duration(milliseconds: elapsedMs));
    _isPaused = userPaused;
    // The lifecycle pause is deliberately NOT restored from the snapshot:
    // the app may have backgrounded or returned while the save was in
    // flight, and the live flag is the current truth (#204 review).
    if (isPaused) _activeElapsed.pause();
    final plannedMs = (session.plannedDurationMinutes ?? 25) * msPerMinute;
    if (_activeElapsed.elapsed.inMilliseconds < plannedMs) {
      _startTimer();
    } else {
      // The boundary is already reached: the bounded backoff retry owns
      // the next completion attempt, and no tick timer runs meanwhile.
      // Freeze the restored segment or it keeps accruing unobserved
      // waiting time into the retried actualDurationMs (#204 gate-3).
      _activeElapsed.pause();
    }
  }

  Future<Result<Session>> _completeSession() async {
    final previousSession = _currentSession!;
    final previousElapsedMs = this.elapsedMs;
    final previousUserPaused = _isPaused;

    _timer?.cancel();
    _activeElapsed.pause();
    final now = _clock.now();
    final completingSession = previousSession.copyWith(
      endTime: now,
      actualDurationMs: _activeElapsed.elapsed.inMilliseconds,
      completed: true,
      status: SessionStatus.completed,
    );
    _currentSession = completingSession;

    // Let a queued paused-row save land first: it must never overwrite the
    // completed row written below.
    if (_hasPendingPersist) {
      await _pendingPersist;
      _hasPendingPersist = false;
    }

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
        previousUserPaused,
        completingSession,
      );
      return Result.failure(e.toString());
    }
    if (saveResult.isFailure) {
      _logger.w('Failed to persist completed session', saveResult.error);
      _restoreAfterFailedSave(
        previousSession,
        previousElapsedMs,
        previousUserPaused,
        completingSession,
      );
      return Result.failure(saveResult.error);
    }

    // A completed session is real activity: refresh lastActivityAt
    // so absence gates reflect this session, not the app launch.
    await (_studentIdService ?? StudentIdService.shared)
        .updateLastActivity();

    final completed = completingSession;
    final elapsedMs = completingSession.actualDurationMs;
    _repository.unregisterLiveSession(completed.id);
    if (identical(_currentSession, completingSession)) {
      _currentSession = null;
      _activeElapsed.reset();
      _isPaused = false;
      _lifecyclePaused = false;
      _tellChange();
    }
    // The completion succeeded: drop any pending backoff retry (#2253).
    _autoCompleteRetryTimer?.cancel();
    _autoCompleteRetryTimer = null;
    _autoCompleteFailures = 0;

    // Sub-minute completions are not announced: the localized
    // body only carries whole minutes, so anything shorter would
    // render as "0 minutes".
    if (elapsedMs >= msPerMinute) {
      final notifResult = await _notificationService?.showSessionComplete(
        id: NotificationIds.sessionCompleteId(_clock.now()),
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

    final previousElapsedMs = elapsedMs;
    final previousIsPaused = _isPaused;

    _timer?.cancel();
    _activeElapsed.pause();
    final now = _clock.now();
    final cancelled = session.copyWith(
      endTime: now,
      actualDurationMs: _activeElapsed.elapsed.inMilliseconds,
      completed: false,
      status: SessionStatus.cancelled,
    );
    _currentSession = cancelled;

    // Let a queued paused-row save land first: it must never overwrite the
    // cancelled row written below.
    if (_hasPendingPersist) {
      await _pendingPersist;
      _hasPendingPersist = false;
    }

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
    _repository.unregisterLiveSession(_currentSession!.id);

    // A newer session may have replaced this one while the save was in
    // flight; never clobber it with the stale snapshot.
    if (identical(_currentSession, cancelled)) {
      _currentSession = null;
      _activeElapsed.reset();
      _isPaused = false;
      _lifecyclePaused = false;
      _tellChange();
    }
    // Cancelled: drop any pending backoff retry (#2253).
    _autoCompleteRetryTimer?.cancel();
    _autoCompleteRetryTimer = null;
    _autoCompleteFailures = 0;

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

  /// Newest sessions for the current student, newest first.
  ///
  /// [type] filters before [limit] is applied, so a caller asking for one
  /// type still gets [limit] rows when they exist (#3395). Reads through the
  /// student-scoped repository query so another profile's rows never leak in.
  Future<Result<List<Session>>> getRecentSessions({int limit = 10, SessionType? type}) async {
    try {
      final studentResult = await _repository.getByStudent(studentId);
      if (studentResult.isFailure) {
        _logger.w('getRecentSessions failed', studentResult.error);
        return Result.failure(studentResult.error);
      }
      final rows = (studentResult.data ?? [])
          .where((s) => type == null || s.type == type)
          .toList()
        ..sort((a, b) => b.startTime.compareTo(a.startTime));
      return Result.success(rows.take(limit).toList());
    } catch (e) {
      _logger.w('getRecentSessions failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> dispose() async {
    try {
      _timer?.cancel();
      _timer = null;
      final session = _currentSession;
      if (session != null) _repository.unregisterLiveSession(session.id);
      _autoCompleteRetryTimer?.cancel();
      _autoCompleteRetryTimer = null;
      return Result.success(null);
    } catch (e) {
      _logger.w('dispose failed', e);
      return Result.failure(e.toString());
    }
  }
}
