// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show planOrchestratorProvider, settingsProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/features/planner/providers/plan_repository_provider.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/presentation/utils/session_utils.dart';
import 'package:studyking/features/sessions/presentation/widgets/session_analytics.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

enum _TrackerBackAction { stay, save, discard }

class SessionTrackerScreen extends ConsumerStatefulWidget {
  final SessionRepository? sessionRepository;
  final String? fixedStudentId;

  /// Reference date for the seven-day analytics chart. Defaults to today.
  final DateTime? analyticsAsOf;

  const SessionTrackerScreen({
    super.key,
    this.sessionRepository,
    this.fixedStudentId,
    this.analyticsAsOf,
  });

  @override
  ConsumerState<SessionTrackerScreen> createState() => _SessionTrackerScreenState();
}

class _SessionTrackerScreenState extends ConsumerState<SessionTrackerScreen> with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('SessionTrackerScreen');
  late SessionRepository _sessionRepository;
  List<Session> _allSessions = [];
  List<Session> _sortedSessions = [];
  int _currentStreak = 0;
  bool _isTrackingSession = false;
  bool _isEndingSession = false;
  DateTime? _sessionStartTime;
  Timer? _timer;
  int _elapsedSeconds = 0;
  /// The persisted record backing the running session. Kept across the
  /// whole run so End finalizes the same entry instead of adding a second
  /// one, and so a process death leaves a recoverable row (#2570).
  Session? _trackingSession;
  int _lastCheckpointSecond = 0;
  static const int _checkpointIntervalSeconds = 30;
  bool _isLoading = true;
  bool _hasError = false;
  List<Subject> _subjects = [];
  String _selectedSubjectId = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionRepository = widget.sessionRepository ?? SessionRepository();
    _loadSessions();
    _loadSubjects();
  }

  Future<void> _loadSubjects() async {
    try {
      final repo = ref.read(subjectRepositoryProvider);
      final result = await repo.getAll();
      if (result.isFailure) {
        // getAll() reports box errors as Result.failure (it does not
        // throw), so without this check a failed read would silently
        // hide the subject picker (#1664).
        _logger.w('Failed to load subjects in session tracker', result.error);
        _showSubjectsLoadError();
        return;
      }
      if (mounted) {
        setState(() {
          _subjects = result.requireData();
          if (_subjects.isNotEmpty && _selectedSubjectId.isEmpty) {
            _selectedSubjectId = _subjects.first.id;
          }
        });
      }
    } catch (e) {
      _logger.w('Failed to load subjects in session tracker', e);
      _showSubjectsLoadError();
    }
  }

  void _showSubjectsLoadError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.failedToLoadSubjects),
        action: SnackBarAction(
          label: AppLocalizations.of(context)!.retry,
          onPressed: _loadSubjects,
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    // Best-effort final checkpoint: the widget can be disposed (tab
    // switch, hot restart) while a session is still running (#2570).
    unawaited(_checkpointTrackingSession());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isTrackingSession) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
      // The periodic timer stops while backgrounded: checkpoint now so a
      // kill before the next tick loses at most one interval (#2570).
      unawaited(_checkpointTrackingSession());
    } else if (state == AppLifecycleState.resumed && _sessionStartTime != null) {
      _elapsedSeconds = DateTime.now().difference(_sessionStartTime!).inSeconds;
      _timer?.cancel();
      _timer = Timer.periodic(Timeouts.second, (_) => _updateElapsed());
    }
  }

  Future<void> _loadSessions() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      final studentId = _currentStudentId();
      // With no student id there is no history to attribute (#2447); ending
      // a tracked period reports the problem.
      final sessionsResult = studentId == null
          ? Result<List<Session>>.success(const [])
          : await _sessionRepository.getByStudent(studentId);
      if (sessionsResult.isFailure) {
        // The repository reports read failures as Result.failure (it does not
        // throw), so without this check the failure would render as an
        // empty history (0 streak) and the error/retry state would be
        // unreachable.
        _logger.w('Failed to load sessions', sessionsResult.error);
        if (mounted) {
          setState(() {
            _isLoading = false;
            _hasError = true;
          });
        }
        return;
      }
      final sessions = sessionsResult.requireData();
      // A row left `inProgress` by a killed process is finalized before it
      // is displayed, so the study period survives the relaunch instead of
      // lingering as a phantom running session (#2570).
      await _recoverInterruptedSessions(sessions);
      if (mounted) {
        setState(() {
          _allSessions = sessions.toList();
          _sortedSessions = List<Session>.from(_allSessions)
            ..sort((a, b) => b.startTime.millisecondsSinceEpoch.compareTo(a.startTime.millisecondsSinceEpoch));
          _isLoading = false;
        });
        await _calculateStats();
      }
    } catch (e) {
      _logger.w('Error loading sessions', e);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  Future<void> _calculateStats() async {
    // Delegate to SessionRepository.getStudentStudyStreak, which
    // filters to actually studied sessions (completed or with a
    // positive duration, so planned/zero-duration rows do not extend
    // the streak) and steps back by calendar day
    // (DateTime(year, month, day - i)) instead of an exact 24h span.
    // A 24h step lands on the previous evening across a DST
    // spring-forward and skips the transition day.
    try {
      // Planned rest days are neutral in the streak walk (#3958). The
      // plan is the only source that knows them; an unreadable id or
      // plan keeps today's behaviour (no rest days) instead of zeroing
      // the streak.
      final studentId = _currentStudentId();
      if (studentId == null) return;
      var restDays = const <DateTime>{};
      if (studentId.isNotEmpty) {
        final planRepo = ref.read(planRepositoryProvider);
        final initResult = await planRepo.init();
        if (initResult.isFailure) {
          _logger.w(
            'Failed to init plan repository for streak rest days',
            initResult.error,
          );
        } else {
          final planResult = await planRepo.loadPlan(studentId);
          if (planResult.isFailure) {
            _logger.w(
              'Failed to load plan for streak rest days',
              planResult.error,
            );
          } else {
            restDays = planResult.data?.restDays ?? const <DateTime>{};
          }
        }
      }
      final streakResult = await _sessionRepository.getStudentStudyStreak(
        studentId,
        restDays: restDays,
      );
      if (!mounted) return;
      if (streakResult.isFailure) {
        _logger.w('Failed to load consecutive study days', streakResult.error);
        // A failed read must surface the error/retry state, never a
        // plausible "0-day streak" (architect-marker: failure-as-empty).
        setState(() => _hasError = true);
        return;
      }
      setState(() => _currentStreak = streakResult.data ?? 0);
    } catch (e) {
      _logger.w('Failed to calculate streak', e);
      if (mounted) {
        setState(() => _hasError = true);
      }
    }
  }

  /// Saves the running session's elapsed time so a process death loses at
  /// most one checkpoint interval (#2570).
  Future<void> _checkpointTrackingSession() async {
    final current = _trackingSession;
    if (current == null || current.studentId.isEmpty) return;
    final checkpoint =
        current.copyWith(actualDurationMs: _elapsedSeconds * 1000);
    _trackingSession = checkpoint;
    await _saveTrackingSession(checkpoint);
  }

  /// Persists a running-session row, mapping a thrown repository error to a
  /// logged [Result] failure instead of an unhandled async error.
  Future<Result<void>> _saveTrackingSession(Session session) async {
    try {
      final result = await _sessionRepository.save(session.id, session);
      if (result.isFailure) {
        _logger.w(
          'Failed to persist running session ${session.id}',
          result.error,
        );
      }
      return result;
    } catch (e) {
      _logger.w('Failed to persist running session ${session.id}', e);
      return Result.failure(e.toString());
    }
  }

  /// Finalizes manual sessions left `inProgress` by a process death.
  ///
  /// The checkpointed elapsed time is the only duration known to have been
  /// observed running; the row is closed at `startTime + elapsed` so it
  /// lands in history as a real session instead of a phantom live timer.
  Future<void> _recoverInterruptedSessions(List<Session> sessions) async {
    final interrupted = sessions
        .where((s) =>
            s.type == SessionType.manual &&
            s.status == SessionStatus.inProgress &&
            !s.completed &&
            s.endTime == null &&
            s.id != _trackingSession?.id)
        .toList();
    for (final stale in interrupted) {
      final recordedMs = stale.actualDurationMs;
      final recovered = stale.copyWith(
        endTime: stale.startTime.add(Duration(milliseconds: recordedMs)),
        actualDurationMs: recordedMs,
        completed: true,
        status: SessionStatus.completed,
      );
      final saveResult = await _saveTrackingSession(recovered);
      if (saveResult.isFailure) continue;
      final index = sessions.indexWhere((s) => s.id == stale.id);
      if (index >= 0) sessions[index] = recovered;
      _logger.i('Recovered interrupted session ${stale.id} (${recordedMs}ms)');
    }
  }

  Future<void> _startSession() async {
    // Never overwrite a live timer reference: a timer restarted on resume
    // (didChangeAppLifecycleState) would otherwise keep firing next to the
    // new one and survive dispose (#1663).
    _timer?.cancel();
    final startTime = DateTime.now();
    final studentId = _currentStudentId() ?? '';
    // A placeholder under an empty student id would be invisible to every
    // student-scoped read and unrecoverable; tracking still runs locally
    // and completion surfaces the id failure instead (#2447).
    final trackingSession = Session(
      id: IdGenerator.generate('session'),
      studentId: studentId,
      subjectId: _selectedSubjectId,
      type: SessionType.manual,
      startTime: startTime,
      status: SessionStatus.inProgress,
    );
    setState(() {
      _isTrackingSession = true;
      _sessionStartTime = startTime;
      _elapsedSeconds = 0;
      _trackingSession = trackingSession;
      _lastCheckpointSecond = 0;
    });

    _timer = Timer.periodic(Timeouts.second, (_) => _updateElapsed());

    // Persist the running session immediately: an app kill, OOM or update
    // mid-session must leave a recoverable record instead of discarding
    // the whole study period (#2570).
    if (studentId.isNotEmpty) {
      await _saveTrackingSession(trackingSession);
    }
  }

  /// Back during tracking must not silently drop the tracked period
  /// (#1753): offer Stay (timer keeps running), Save and Exit (persists
  /// exactly one completed session for the tracked elapsed time), or
  /// Discard and Exit (repository left unchanged).
  Future<void> _confirmBackDuringTracking() async {
    if (!_isTrackingSession || _isEndingSession || !mounted) return;
    final l10n = AppLocalizations.of(context)!;
    final navigator = Navigator.of(context);
    final action = await showDialog<_TrackerBackAction>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.unsavedChanges),
        content: Text(l10n.unsavedChangesDescription),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _TrackerBackAction.stay),
            child: Text(l10n.stay),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _TrackerBackAction.discard),
            child: Text(l10n.discardAndExit),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _TrackerBackAction.save),
            child: Text(l10n.saveAndExit),
          ),
        ],
      ),
    );
    if (action == null ||
        action == _TrackerBackAction.stay ||
        !mounted ||
        !_isTrackingSession) {
      return;
    }

    if (action == _TrackerBackAction.discard) {
      _timer?.cancel();
      // The placeholder persisted at Start (#2570) must go too, otherwise
      // the discarded period would be recovered as a real session on the
      // next launch.
      final discardedId = _trackingSession?.id;
      setState(() {
        _isTrackingSession = false;
        _sessionStartTime = null;
        _elapsedSeconds = 0;
        _trackingSession = null;
        _lastCheckpointSecond = 0;
      });
      if (discardedId != null) {
        try {
          final deleteResult = await _sessionRepository.delete(discardedId);
          if (deleteResult.isFailure) {
            _logger.w(
              'Failed to delete discarded session placeholder',
              deleteResult.error,
            );
          }
        } catch (e) {
          _logger.w('Failed to delete discarded session placeholder', e);
        }
      }
      // Pop after the rebuild so PopScope (canPop now true) allows it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) navigator.pop();
      });
      return;
    }

    // Save and exit: capture the elapsed period at confirmation time so
    // the persisted duration matches the tracked time even if the write
    // itself takes a while. Delegates to the same completion routine as
    // the End button so persistence, adherence/mastery bookkeeping, the
    // refresh and error handling exist once (#1753).
    final startTime = _sessionStartTime;
    if (startTime == null) return;
    final endTime = DateTime.now();
    setState(() => _isEndingSession = true);
    final saved = await _completeTrackedSession(
      startTime: startTime,
      endTime: endTime,
      questionsAnswered: 0,
      correctAnswers: 0,
    );
    if (!saved || !mounted) return;
    // The completion routine already reset the tracking state, so
    // PopScope's canPop is true and the route can pop normally.
    navigator.pop();
  }

  void _updateElapsed() {
    if (_sessionStartTime == null) return;
    if (mounted) {
      setState(() {
        _elapsedSeconds = DateTime.now().difference(_sessionStartTime!).inSeconds;
      });
    }
    if (_elapsedSeconds - _lastCheckpointSecond >= _checkpointIntervalSeconds) {
      _lastCheckpointSecond = _elapsedSeconds;
      unawaited(_checkpointTrackingSession());
    }
  }

  void _resumeTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(Timeouts.second, (_) => _updateElapsed());
  }

  /// Reads the student id for session completion.
  ///
  /// Returns null (after surfacing the failure) when the id cannot be
  /// read, so a session is never silently persisted under an empty
  /// student id.
  String? _readStudentId() {
    final id = _currentStudentId();
    if (id == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
      );
    }
    return id;
  }

  /// The student whose history this screen shows and writes (#2447).
  String? _currentStudentId() {
    final fixed = widget.fixedStudentId;
    if (fixed != null && fixed.isNotEmpty) return fixed;
    final result = ref.read(studentIdServiceProvider).getStudentId();
    // No UI here: this runs from initState too (via _loadSessions).
    // _readStudentId surfaces the failure for user-initiated actions.
    if (result.isFailure) {
      _logger.w('Failed to read the student id',
          result.error ?? 'empty student id');
      return null;
    }
    final id = result.requireData();
    if (id.isEmpty) {
      _logger.w('Failed to read the student id', 'empty student id');
      return null;
    }
    return id;
  }

  /// The single completion path for a tracked period, shared by the End
  /// button and the back-save action (#1753): persists exactly one
  /// completed [Session], then runs the plan-adherence and mastery
  /// bookkeeping and refreshes the session list.
  ///
  /// Returns false when nothing was persisted (student id unavailable or
  /// save failed) and leaves the in-flight flag cleared; the caller
  /// decides whether to keep tracking and resume the timer.
  Future<bool> _completeTrackedSession({
    required DateTime startTime,
    required DateTime endTime,
    required int questionsAnswered,
    required int correctAnswers,
  }) async {
    final studentId = _readStudentId();
    if (studentId == null) {
      if (mounted) setState(() => _isEndingSession = false);
      return false;
    }
    final duration = endTime.difference(startTime).inMilliseconds;

    try {
      // Finalize the placeholder persisted at Start: reusing its id keeps
      // exactly one record for the study period. A fresh record is the
      // fallback when the placeholder save never happened (#2570).
      final tracking =
          _trackingSession ??
          Session(
            id: IdGenerator.generate('session'),
            startTime: startTime,
            studentId: studentId,
            subjectId: _selectedSubjectId,
            type: SessionType.manual,
            status: SessionStatus.inProgress,
          );
      final session = tracking.copyWith(
        startTime: startTime,
        endTime: endTime,
        actualDurationMs: duration,
        questionsAnswered: questionsAnswered,
        correctAnswers: correctAnswers,
        studentId: studentId,
        subjectId: _selectedSubjectId.isEmpty ? null : _selectedSubjectId,
        type: SessionType.manual,
        completed: true,
        status: SessionStatus.completed,
      );
      final saveResult = await _sessionRepository.save(session.id, session);
      if (saveResult.isFailure) {
        // Repository.save reports write failures as Result.failure (it does
        // not throw), so the checked result — not the catch below — is the
        // realistic failure path.
        _logger.w('Failed to save manual session', saveResult.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!
                  .failedToSaveSession(saveResult.error ?? '')),
            ),
          );
          setState(() => _isEndingSession = false);
        }
        // Skip adherence/mastery tracking for the session that was not
        // persisted.
        return false;
      }
    } catch (e) {
      _logger.w('Failed to save manual session', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.failedToSaveSession(''))),
        );
        setState(() => _isEndingSession = false);
      }
      return false;
    }

    // The running placeholder is now a final record: nothing left to
    // checkpoint or recover.
    _trackingSession = null;

    // Track plan adherence through the canonical orchestrator: it skips
    // rest days and merges the day's actuals into one row per calendar
    // day instead of writing a raw row per session (#3419).
    try {
      final recordResult = await ref
          .read(planOrchestratorProvider)
          .recordActivity(
            studentId: studentId,
            actualMinutes: duration ~/ Duration.millisecondsPerMinute,
            actualQuestions: questionsAnswered,
          );
      if (recordResult.isFailure) {
        _logger.w('Failed to record plan adherence for ${redactIdentifier(studentId)}',
            recordResult.error);
      }
    } catch (e) {
      _logger.w('Failed to track plan adherence after session', e);
    }

    // Track mastery improvement for topics practiced. The tracker comes
    // from a long-lived provider: a fresh tracker per session would forget
    // the previous mastery state and never persist an improvement metric
    // (#2448).
    try {
      final instrumentation = ref.read(instrumentationServiceProvider);
      await instrumentation.init();
      final masteryService = ref.read(masteryGraphServiceProvider);
      final masteryInit = await masteryService.init();
      if (masteryInit.isFailure) {
        _logger.w('Failed to initialize mastery service', masteryInit.error);
      }
      final weakResult = await masteryService.getWeakTopics(studentId);
      if (weakResult.isSuccess) {
        for (final state in weakResult.data!) {
          final trackResult =
              await instrumentation.trackMasteryImprovement(studentId, state.topicId);
          if (trackResult.isFailure) {
            _logger.w(
              'Failed to track mastery improvement for '
              '${redactIdentifier(studentId)}/${state.topicId}',
              trackResult.error,
            );
          }
        }
      } else {
        _logger.w(
          'Failed to load weak topics for ${redactIdentifier(studentId)}',
          weakResult.error,
        );
      }
    } catch (e) {
      _logger.w('Failed to track mastery improvement after session', e);
    }

    if (!mounted) return true;

    _timer?.cancel();
    setState(() {
      _isTrackingSession = false;
      _sessionStartTime = null;
      _isEndingSession = false;
    });

    await _loadSessions();
    return true;
  }

  Future<void> _endSession() async {
    if (_isEndingSession) return;
    _timer?.cancel();

    if (_sessionStartTime == null) return;

    final endTime = DateTime.now();
    final startTime = _sessionStartTime!;

    if (!mounted) return;

    // Set the in-flight flag before the dialog: a second tap while the
    // save chain runs must not open another dialog and persist a second
    // session for the same study period.
    setState(() => _isEndingSession = true);

    final stats = await showDialog<_SessionEndStats>(
      context: context,
      builder: (context) => const _SessionEndDialog(),
    );

    if (!mounted) return;

    if (stats == null) {
      // Dialog dismissed without saving: keep tracking and re-enable End.
      setState(() => _isEndingSession = false);
      _resumeTimer();
      return;
    }

    final saved = await _completeTrackedSession(
      startTime: startTime,
      endTime: endTime,
      questionsAnswered: stats.questionsAnswered,
      correctAnswers: stats.correctAnswers,
    );
    // A failed completion keeps tracking so the period is not lost;
    // resume the timer so it can be retried.
    if (!saved && mounted) _resumeTimer();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    final l10n = AppLocalizations.of(context)!;
    final subjectDropdown = safeDropdown<String>(
      items: _subjects.map(
        (s) => DropdownMenuItem(
          value: s.id,
          child: Text(s.name, overflow: TextOverflow.ellipsis),
        ),
      ),
      current: _selectedSubjectId.isEmpty ? null : _selectedSubjectId,
    );

    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: N77Head(l10n.studySessionTracker),
        ),
        body: const LoadingIndicator(),
      );
    }

    if (_hasError) {
      return Scaffold(
        appBar: AppBar(
          title: N77Head(l10n.studySessionTracker),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
              const SizedBox(height: 16),
              Text(
                l10n.errorOccurred,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _loadSessions,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: !_isTrackingSession,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _confirmBackDuringTracking();
      },
      child: Scaffold(
      appBar: AppBar(
        title: N77Head(l10n.studySessionTracker),
      ),
      body: SafeArea(
        child: Padding(
          padding: ResponsiveUtils.screenPadding(context),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: FocusTraversalGroup(
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GradientContainer(
                accent: theme.colorScheme.primary,
                borderRadius: AppRadius.lg,
                padding: ResponsiveUtils.cardPadding(context),
                child: Column(
                  crossAxisAlignment: city == null
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            _isTrackingSession ? l10n.currentSession : l10n.noActiveSession,
                            style: theme.textTheme.titleLarge?.copyWith(
                            color: _isTrackingSession ? theme.colorScheme.primary : theme.textTheme.bodyMedium?.color,
                            fontWeight: AppWeight.emphasis,
                            ),
                          ),
                        ),
                        Icon(
                          _isTrackingSession ? Icons.timer : Icons.timer_off,
                          color: _isTrackingSession ? theme.colorScheme.primary : theme.textTheme.bodyMedium?.color,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      // Readable on demand, but never a live region: the
                      // label changes every tick and would interrupt all
                      // other speech for the whole session (#3349, #1376).
                      label: _isTrackingSession
                          ? '${l10n.currentSession}: ${formatDurationFromContext(context, Duration(seconds: _elapsedSeconds))}'
                          : l10n.tapStartToBegin,
                      child: ExcludeSemantics(
                        child: Text(
                          _isTrackingSession ? formatDurationFromContext(context, Duration(seconds: _elapsedSeconds)) : l10n.tapStartToBegin,
                          // With a room only the running time is set large.
                          style: hasRoomBehind(context) && !_isTrackingSession
                              ? theme.textTheme.headlineSmall
                              : theme.textTheme.displayLarge?.copyWith(
                            fontWeight: AppWeight.title,
                            fontSize: (MediaQuery.sizeOf(context).shortestSide * 0.09).clamp(36.0, 64.0),
                            color: _isTrackingSession ? theme.colorScheme.primary : theme.textTheme.bodyMedium?.color,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!_isTrackingSession && _subjects.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: DropdownButtonFormField<String>(
                          initialValue: subjectDropdown.value,
                          decoration: InputDecoration(
                            labelText: l10n.subject,
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                          ),
                          items: subjectDropdown.items,
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _selectedSubjectId = v);
                            }
                          },
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: city == null
                          ? WrapAlignment.center
                          : WrapAlignment.start,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isTrackingSession ? null : _startSession,
                          icon: const Icon(Icons.play_arrow),
                          label: Text(l10n.start),
                          style: R99Press.on(context, ElevatedButton.styleFrom(
                            backgroundColor: archive?.accent ?? city?.act ?? (_isTrackingSession ? theme.disabledColor : theme.colorScheme.primary),
                            foregroundColor: archive?.onAccent ?? city?.onAct ?? theme.colorScheme.onPrimary,
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                            minimumSize: city == null || _isTrackingSession
                                ? const Size(48, 48)
                                : ResponsiveUtils.breakpointOf(context).isXs
                                ? const Size.fromHeight(48)
                                : const Size(N77Key.width, 48),
                          )),
                        ),
                        if (_isTrackingSession)
                          ElevatedButton.icon(
                            onPressed: _isEndingSession ? null : _endSession,
                            icon: const Icon(Icons.stop),
                            label: Text(l10n.end),
                            style: R99Press.on(context, ElevatedButton.styleFrom(
                              backgroundColor: theme.colorScheme.error,
                              foregroundColor: theme.colorScheme.onError,
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                              minimumSize: const Size(48, 48),
                            )),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              SessionAnalyticsWidget(
                asOf: widget.analyticsAsOf,
                sessions: _allSessions,
                currentStreak: _currentStreak,
                subjectNames: {for (final s in _subjects) s.id: s.name},
                reduceMotion: ref.watch(settingsProvider).reduceMotion,
              ),
              const SizedBox(height: 24),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      l10n.recentSessions,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: AppWeight.emphasis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_allSessions.isNotEmpty)
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 4),
                              child: Text(
                                l10n.ofLabel(_sortedSessions.take(5).length, _allSessions.length),
                                style: theme.textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        Semantics(
                          label: l10n.viewAll,
                          child: TextButton(
                            onPressed: () async {
                              // Sessions can be deleted, undone or dismissed in
                              // history, so reload on return: the tracker only
                              // read them in initState before (#1205).
                              await Navigator.pushNamed(
                                context,
                                AppRoutes.sessionHistory,
                              );
                              if (!mounted) return;
                              await _loadSessions();
                            },
                            child: Text(l10n.viewAll),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              _buildRecentSessionsList(theme),
            ],
            ),
          ),
        ),
      ),
      ),
    ),
    );
  }

  Widget _buildRecentSessionsList(ThemeData theme) {
    final l10n = AppLocalizations.of(context)!;
    if (_allSessions.isEmpty) {
      if (hasRoomBehind(context)) {
        return EmptyStateWidget(
          icon: Icons.history,
          title: l10n.noSessionsYet,
          subtitle: l10n.startYourFirstSession,
        );
      }
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history, size: ResponsiveUtils.emptyStateIconSize(context), color: theme.disabledColor),
            const SizedBox(height: 8),
            Text(l10n.noSessionsYet, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Text(l10n.startYourFirstSession, style: theme.textTheme.bodySmall),
          ],
        ),
      );
    }

    final recentSessions = _sortedSessions.take(5).toList();

    return FocusTraversalGroup(
      child: ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: recentSessions.length,
      itemBuilder: (context, index) {
        final session = recentSessions[index];
        final position = _sortedSessions.indexOf(session);

        final icon = sessionIcon(session.type);
        final color = sessionColor(session.type, theme);

        if (N77Style.maybeOf(context) case final city?) {
          return N77Row(
            style: city,
            leading: N77Tile(style: city, icon: icon),
            title: l10n.sessionNumber(_sortedSessions.length - position),
            subtitle: Text(formatDateFromContext(context, session.startTime)),
            trailing: Text(
              formatDurationFromContext(
                context,
                Duration(milliseconds: session.actualDurationMs),
              ),
              style: N77Type.style(size: 17, color: city.text),
            ),
          );
        }
        if (R99Style.maybeOf(context) case final archive?) {
          return R99LedgerRow(
            style: archive,
            icon: icon,
            title: l10n.sessionNumber(_sortedSessions.length - position),
            subtitle: Text(formatDateFromContext(context, session.startTime)),
            trailing: Text(
              formatDurationFromContext(context, session.actualDuration),
              style: R99Figure.valueStyle(context, archive).apply(fontSizeFactor: 0.62),
            ),
            dense: true,
          );
        }
        return Semantics(
          label: l10n.sessionNumber(_sortedSessions.length - position),
          child: Card(
            margin: EdgeInsets.only(bottom: ResponsiveUtils.verticalSpacing(context) * 0.75),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: AppRadius.circularSm,
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              title: Row(
                children: [
                  Text(
                    l10n.sessionNumber(_sortedSessions.length - position),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: AppWeight.title),
                  ),
                  const SizedBox(width: 6),
                  Icon(icon, size: 14, color: color),
                ],
              ),
              subtitle: MergeSemantics(
                child: Text(
                  '${formatDurationFromContext(context, session.actualDuration)} • ${formatDateFromContext(context, session.startTime)}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              trailing: Text(
                formatDurationFromContext(context, session.actualDuration),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: AppWeight.emphasis,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        );
      },
    ),
    );
  }
}

class _SessionEndStats {
  final int questionsAnswered;
  final int correctAnswers;

  const _SessionEndStats({required this.questionsAnswered, required this.correctAnswers});
}

class _SessionEndDialog extends StatefulWidget {
  const _SessionEndDialog();

  @override
  State<_SessionEndDialog> createState() => _SessionEndDialogState();
}

class _SessionEndDialogState extends State<_SessionEndDialog> {
  final _formKey = GlobalKey<FormState>();
  final _questionsController = TextEditingController(text: '0');
  final _correctController = TextEditingController(text: '0');

  @override
  void dispose() {
    _questionsController.dispose();
    _correctController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      final questions = int.parse(_questionsController.text);
      final correct = int.parse(_correctController.text);
      Navigator.pop(
        context,
        _SessionEndStats(questionsAnswered: questions, correctAnswers: correct),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.sessionComplete),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.howManyQuestions),
            const SizedBox(height: 8),
            TextFormField(
              controller: _questionsController,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.questionsAnswered,
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                final n = int.tryParse(value ?? '');
                if (n == null || n < 0) return l10n.valueMustBePositive;
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _correctController,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: l10n.correctAnswers,
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                final n = int.tryParse(value ?? '');
                if (n == null || n < 0) return l10n.valueMustBePositive;
                final questions = int.tryParse(_questionsController.text) ?? 0;
                if (n > questions) return l10n.correctExceedsQuestions;
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.pop(context, const _SessionEndStats(questionsAnswered: 0, correctAnswers: 0)),
          child: Text(l10n.skip),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
