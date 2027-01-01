// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/n77/n77_carry.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/core/providers/app_providers.dart' show ShellTab, shellTabProvider, settingsProvider, planOrchestratorProvider;
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/focus_timer_widget.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/inline_practice_widget.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/session_summary_card.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart' show FocusSessionRepositoryInitException, endedFocusBreakProvider, focusCompletionEffectsProvider, focusSessionRepositoryProvider, studyTimerServiceProvider;
import 'package:studyking/features/sessions/services/session_migration_service.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/providers/service_providers.dart' show StudentIdResolver;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';

class FocusTimerScreen extends ConsumerStatefulWidget {
  final String? preselectedSubjectId;
  final String? preselectedTopicId;

  /// Human-readable title for [preselectedTopicId]; the lesson-practice
  /// chip shows this, never the raw id (#857). Falls back to the plain
  /// lesson-practice label when null/blank.
  final String? preselectedTopicTitle;
  final int? defaultDurationMinutes;

  const FocusTimerScreen({
    super.key,
    this.preselectedSubjectId,
    this.preselectedTopicId,
    this.preselectedTopicTitle,
    this.defaultDurationMinutes,
  });

  @override
  ConsumerState<FocusTimerScreen> createState() => _FocusTimerScreenState();
}

class _FocusTimerScreenState extends ConsumerState<FocusTimerScreen> with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('FocusTimerScreen');
  late final StudyTimerService _service;
  bool _initializationStarted = false;

  bool _initialized = false;
  int _selectedMinutes = 25;
  Session? _completedSession;
  bool _inBreak = false;
  int _breakRemaining = 0;
  int _breakDuration = 300;
  Timer? _breakTimer;
  DateTime? _breakTimerCancelledAt;
  String _selectedSubjectId = '';

  /// What the student picked, or null for what the page opens with.
  bool? _pickedStudyMode;

  /// Practice instead of the timer. With a room the page opens with the timer,
  /// which is what the hourglass beside it promises, unless a lesson sent the
  /// student here to practice.
  bool get _studyMode =>
      _pickedStudyMode ??
      (!hasRoomBehind(context) || widget.preselectedTopicId != null);

  FocusSessionType _sessionType = FocusSessionType.spacedRepetition;
  Map<String, double> _masteryBeforeValues = {};
  bool _masteryBeforeUnavailable = false;

  Map<String, dynamic>? _todayStats;
  int _weeklyMs = 0;
  List<Session> _recentSessions = [];

  List<Subject> _subjects = [];
  Map<String, int> _dueCounts = {};

  bool _showOnboarding = false;

  bool _inlinePracticeActive = false;
  bool _savingSummary = false;
  /// Once-flag for the inline-practice adherence record: a retry or a
  /// re-entrant completion must never record the same practice twice.
  bool _hasRecordedInlineActivity = false;
  Subject? _inlinePracticeSubject;
  DateTime? _inlinePracticeStartedAt;
  FocusSession? _lastFocusSession;
  int _inlinePracticeQuestionCount = 10;
  /// Session type for the current inline practice run; null means the chip
  /// selection applies. "Review due questions" forces spaced repetition
  /// without changing the chips (#2196).
  FocusSessionType? _inlinePracticeTypeOverride;
  /// Set when the practice reaches its summary, holding what Close would
  /// persist, so the header X can route through the same completion path
  /// instead of dropping the FocusSession (#2198).
  ({int correct, int total, Map<String, TopicAccuracy> perTopic})?
      _inlinePracticePendingSummary;

  /// Subjects that have a question, or null as long as that is not known.
  Set<String>? _withQuestions;

  /// Minimum question count for an all-subjects review run; applied to that
  /// run only, never written back into [_inlinePracticeQuestionCount].
  static const int _allSubjectsMinQuestionCount = 50;

  bool _subjectsError = false;
  bool _dueCountsError = false;
  bool _statsError = false;
  bool _focusStorageError = false;
  bool _focusStorageRetrying = false;

  int _lastMidSessionCapCheckMs = 0;
  bool _starting = false;
  bool _timerActionInFlight = false;
  bool _capDialogOpen = false;
  bool _hubLaunching = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service = ref.read(studyTimerServiceProvider);
    if (widget.defaultDurationMinutes != null && widget.defaultDurationMinutes! > 0) {
      // Clamp to the setup Slider range (1..180): a route-supplied
      // duration above 180 would otherwise trip the Slider assert (#2672).
      _selectedMinutes = widget.defaultDurationMinutes!.clamp(1, 180);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MainScreen mounts all tabs up front and disables tickers offstage.
    // A hidden mount must not consume the student's first Focus visit.
    if (_initializationStarted || !TickerMode.valuesOf(context).enabled) return;
    _initializationStarted = true;
    unawaited(_initService());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_service.hasActiveSession) {
        // Lifts only the lifecycle pause: a student's explicit pause is
        // never cleared by returning to the foreground (#204).
        _service.resumeFromLifecycle();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      // One semantics for study time (canonical-suspended-study-time):
      // leaving the foreground pauses the clock instead of letting
      // suspended time accrue and reconciling it back on resume.
      if (_service.hasActiveSession) {
        _service.pauseForLifecycle();
      }
    }
    if (!_inBreak) return;
    if (state == AppLifecycleState.paused) {
      // The break timer cannot run while the app is backgrounded; remember
      // when it stopped so the time away is consumed on resume (#1431).
      _breakTimer?.cancel();
      _breakTimer = null;
      _breakTimerCancelledAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      _reconcileBreakTime();
    }
  }

  /// Consumes the wall-clock time the break timer spent cancelled while the
  /// app was backgrounded, then restarts the break or ends it when the break
  /// already expired in the background (#1431).
  void _reconcileBreakTime() {
    final cancelledAt = _breakTimerCancelledAt;
    _breakTimerCancelledAt = null;
    if (cancelledAt != null) {
      final elapsedSeconds = DateTime.now().difference(cancelledAt).inSeconds;
      setState(() {
        _breakRemaining =
            _breakRemaining > elapsedSeconds ? _breakRemaining - elapsedSeconds : 0;
      });
    }
    if (_breakRemaining <= 0) {
      _endBreak(expired: true);
      return;
    }
    _startBreakTimer();
  }

  /// Ends the break, here and on any other mounted Focus screen.
  void _endBreak({bool expired = false}) {
    final sessionId = _completedSession?.id;
    if (sessionId == null) {
      _leaveBreak();
      return;
    }
    ref.read(endedFocusBreakProvider.notifier).state =
        (sessionId: sessionId, expired: expired);
  }

  void _onBreakEnded(({String sessionId, bool expired})? ended) {
    if (ended == null || !_inBreak || ended.sessionId != _completedSession?.id) {
      return;
    }
    _leaveBreak();
    // The countdown replaces the view, not a tap, so say so (#4130). The
    // message is a live region; only the screen in front shows it.
    final inFront = TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (ended.expired && inFront) {
      showAppSnackBar(context, AppLocalizations.of(context)!.breakOver);
    }
  }

  /// Returns to the regular focus view.
  void _leaveBreak() {
    _breakTimer?.cancel();
    _breakTimer = null;
    _breakTimerCancelledAt = null;
    setState(() {
      _inBreak = false;
      _completedSession = null;
    });
  }

  Future<void> _initService() async {
    try {
      _service.addOnSessionComplete(_onSessionComplete);
      _service.addOnTick(_onTick);
      // Keep the root-scoped completion listener alive: it owns the
      // adherence/badge side effects so they survive this screen being
      // unmounted while the timer keeps running (issue #2197).
      ref.read(focusCompletionEffectsProvider);
      await _loadStats();
      if (!mounted) return;

      await _loadLastFocusSession();
      if (!mounted) return;

      final settingsLoad =
          await ref.read(settingsProvider.notifier).loadSettings();
      if (!mounted) return;
      if (settingsLoad.isFailure) {
        // Keep the session usable with defaults, but never pretend the load
        // succeeded: the shell banner exposes the error and a retry (#2646).
        _logger.w(
          'Continuing the focus session with default settings after a failed '
          'settings load',
          settingsLoad.error,
        );
      }
      final settings = ref.read(settingsProvider);
      _breakDuration = settings.breakDurationSeconds;
      if (widget.defaultDurationMinutes == null && settings.sessionDurationMinutes > 0) {
        // Restored settings can carry any int (e.g. from a backup); clamp
        // to the Slider range so setup renders without an assert (#2672).
        _selectedMinutes = settings.sessionDurationMinutes.clamp(1, 180);
      }

      if (settings.firstFocusVisit) {
        _showOnboarding = true;
        try {
          // Await the write and inspect the Result: the flag is only
          // cleared once it actually persisted. A failure is logged (the
          // flag stays true and the write retries next launch) instead of
          // being silently discarded and re-showing onboarding forever
          // (#1571, #2020).
          final visitResult = await ref
              .read(settingsProvider.notifier)
              .updateSettings(const SettingsUpdate(firstFocusVisit: false));
          if (visitResult.isFailure) {
            _logger.w(
              'Failed to persist first focus visit flag; onboarding will show again next launch',
              visitResult.error,
            );
          }
        } catch (e) {
          _logger.w('Failed to update first focus visit', e);
        }
      }

      if (mounted) {
        setState(() => _initialized = true);
      }
      _loadInitialData();
      unawaited(_maybeRestoreActiveSession());
    } catch (e) {
      _logger.w('Failed to initialize', e);
      if (mounted) {
        setState(() => _initialized = true);
      }
    }
  }

  /// Loads the last persisted focus session. Every `ref` use after an await
  /// is guarded by [mounted] (#2652): the route can be popped while a
  /// dependency future is still resolving, and Riverpod throws on a
  /// disposed ref. A failed repository init surfaces as a dedicated error
  /// state with retry instead of a dead repository (#2701).
  Future<void> _loadLastFocusSession() async {
    try {
      final focusSessionRepo = await ref.read(focusSessionRepositoryProvider.future);
      if (!mounted) return;
      final studentId = await ref.requireStudentId();
      if (!mounted) return;
      final lastSessionResult = await focusSessionRepo.getLatest(studentId);
      if (lastSessionResult.isFailure) {
        _logger.w('Failed to load last focus session', lastSessionResult.error);
      } else {
        final latest = lastSessionResult.data!;
        if (latest.isPartial) {
          // Some stored sessions could not be decoded, so resuming the
          // latest readable one may skip the true latest (#2622).
          _logger.w(
            'Some focus sessions could not be decoded; the resumed session '
            'may not be the latest: ${latest.failedKeys.join(', ')}',
          );
        }
        _lastFocusSession = latest.data;
      }
      if (mounted) {
        setState(() => _focusStorageError = false);
      }
    } on FocusSessionRepositoryInitException catch (e) {
      _logger.w('Focus session storage unavailable', e);
      if (mounted) {
        setState(() => _focusStorageError = true);
      }
    } catch (e) {
      _logger.w('Failed to load persisted focus session', e);
    }
  }

  Future<void> _retryFocusStorage() async {
    if (_focusStorageRetrying) return;
    setState(() => _focusStorageRetrying = true);
    // Rebuild the provider so init() runs again against the now-available box.
    ref.invalidate(focusSessionRepositoryProvider);
    await _loadLastFocusSession();
    if (!mounted) return;
    setState(() => _focusStorageRetrying = false);
  }

  Future<void> _loadInitialData() async {
    await _loadSubjects();
    await _loadDueCounts();
  }

  /// Offers Resume / Dismiss for a focus session persisted before a restart
  /// (#3483): the in-memory timer is gone, but the row still counts as
  /// running and the 24h sweep would later zero its studied time.
  Future<void> _maybeRestoreActiveSession() async {
    if (_service.hasActiveSession) return;
    final result = await _service.getRestorableSession();
    if (result.isFailure) {
      _logger.w('Failed to look for a restorable focus session', result.error);
      return;
    }
    final session = result.data;
    if (session == null || !mounted || _service.hasActiveSession) return;

    final l10n = AppLocalizations.of(context)!;
    final resume = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.resumeFocusSessionTitle),
        content: Text(l10n.resumeFocusSessionBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.dismissSessionKeepTime),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.resume),
          ),
        ],
      ),
    );
    // Back-button dismissal of the dialog leaves the row untouched for the
    // next visit (and the stale sweep now credits it).
    if (!mounted || resume == null) return;
    // Another mounted focus screen may have adopted the row while the
    // dialog was open; never clobber its live session.
    if (_service.hasActiveSession) return;

    final adopted = await _service.adoptSession(session);
    if (adopted.isFailure) {
      _logger.w('Failed to restore focus session', adopted.error);
      return;
    }
    if (resume) {
      if (mounted) setState(() {});
      return;
    }
    // Dismiss: close the row once with the reconciled credit.
    final completed = await _service.completeSession();
    if (completed.isFailure) {
      _logger.w('Failed to close restored focus session', completed.error);
      if (mounted) {
        final errorL10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(errorL10n.failedToSaveSession(completed.error ?? ''))),
        );
      }
      return;
    }
    // The completion callback treats every completion as a just-finished
    // study block and starts the break; a reconciled session did not just
    // finish, so there is no break to take. The remaining completion side
    // effects (adherence, badges, stats) match the history screen's
    // dismiss-with-credit path and are kept.
    _breakTimer?.cancel();
    if (mounted) {
      _endBreak();
      await _loadStats();
    }
  }

  Future<void> _loadSubjects() async {
    try {
      // The subjects notifier awaits SubjectRepository.init() in build(),
      // so the first read is AsyncLoading. A one-shot `valueOrNull` read
      // would silently give up and never reload once it resolves
      // (#1701/#853), leaving the keep-alive hub on the empty state for
      // the whole session: await the provider future so a pending build
      // is waited on and an AsyncError surfaces as the error state
      // instead of "no subjects" (retry card via `_subjectsError`).
      if (ref.read(subjectsRepositoryProvider).hasError) {
        // Retrying an errored provider rethrows its cached error;
        // invalidate so build (and repository init) runs again.
        ref.invalidate(subjectsRepositoryProvider);
      }
      final subjectRepo = await ref.read(subjectsRepositoryProvider.future);
      final result = await subjectRepo.getAll();
      if (result.isFailure) {
        _logger.w('Failed to load subjects', result.error);
        if (mounted) {
          setState(() => _subjectsError = true);
        }
        return;
      }
      final subjects = result.data ?? [];
      if (mounted) {
        setState(() {
          _subjects = subjects;
          _subjectsError = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load subjects', e);
      if (mounted) {
        setState(() => _subjectsError = true);
      }
    }
  }

  Future<void> _loadDueCounts() async {
    if (_subjects.isEmpty) return;
    try {
      final srService = ref.read(spacedRepetitionServiceProvider);
      // One grouped pass over the question box for all subjects instead
      // of a sequential full scan per subject (#2673).
      final result = await srService.getPracticeCountsBySubject(
        _subjects.map((s) => s.id).toList(),
      );
      if (result.isFailure) {
        _logger.w('Failed to load due counts', result.error);
        if (mounted) {
          setState(() => _dueCountsError = true);
        }
        return;
      }
      final dueCounts = result.data ?? <String, int>{};
      if (mounted) {
        setState(() {
          _dueCounts = dueCounts;
          _dueCountsError = false;
        });
      }
      // Nothing due can also mean that there is nothing at all.
      final questions = await ref.read(questionRepositoryProvider).getAll();
      if (mounted && questions.isSuccess) {
        setState(() {
          _withQuestions = {
            for (final question in questions.data ?? const <Question>[])
              question.subjectId,
          };
        });
      }
    } catch (e) {
      _logger.w('Failed to load due counts', e);
      if (mounted) {
        setState(() => _dueCountsError = true);
      }
    }
  }

  void _onSessionComplete(Session session) {
    if (!mounted) return;
    _resetMidSessionCapCheck();
    // Read now: the tab lives as long as the app, and the setting may have
    // changed since it opened (#4057).
    _breakDuration = ref.read(settingsProvider).breakDurationSeconds;
    setState(() {
      _completedSession = session;
      _inBreak = true;
      _breakRemaining = _breakDuration;
      _breakTimerCancelledAt = null;
      _startBreakTimer();
    });
    unawaited(_loadStats());
    // Adherence recording and badge checks are owned by the root-scoped
    // focusCompletionEffectsProvider so they also run when this screen is
    // unmounted while the timer keeps running (issue #2197).
  }

  void _dismissOnboarding() {
    setState(() => _showOnboarding = false);
  }

  Future<void> _checkMidSessionCap() async {
    if (!_service.hasActiveSession || _capDialogOpen) return;
    try {
      final exceededResult = await _service.isDailyCapExceededMidSession();
      if (exceededResult.isFailure) {
        // A failed cap read is not "no cap": the daily limit is a safety
        // limit, so the failure is surfaced and the student decides to
        // retry or end the session instead of silently continuing past it
        // (#1288, #2637).
        _logger.w(
          'Failed to check mid-session daily cap; failing closed',
          exceededResult.error,
        );
        await _showCapCheckFailedDialog();
        return;
      }
      final exceeded = exceededResult.data ?? false;
      // The session may have ended while the cap check was in flight
      // (tick auto-complete / background reconciliation); showing the
      // dialog then would surface a stale End action over the break view.
      if (exceeded && mounted && !_capDialogOpen && _service.hasActiveSession) {
        _capDialogOpen = true;
        try {
          final l10n = AppLocalizations.of(context)!;
          await showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(l10n.dailyLimitReached),
              content: Text(l10n.dailyLimitReachedBody),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(l10n.continueAnyway),
                ),
                FilledButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    // Session may have ended while this dialog was open;
                    // completing again would fail with No_active_session.
                    if (!_service.hasActiveSession) return;
                    final endResult = await _service.completeSession();
                    if (!mounted) return;
                    if (endResult.isFailure) {
                      final errorL10n = AppLocalizations.of(context)!;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content: Text(errorL10n
                                .failedToSaveSession(endResult.error ?? ''))),
                      );
                      return;
                    }
                    setState(() {});
                  },
                  child: Text(l10n.endSession),
                ),
              ],
            ),
          );
        } finally {
          _capDialogOpen = false;
        }
      }
    } catch (e) {
      _logger.w('Failed to check mid-session daily cap', e);
      _capDialogOpen = false;
    }
  }

  /// The cap state is unknown because the read failed. Fail closed: warn
  /// and offer Retry (re-run the check) or End Session, rather than
  /// assuming there is no limit (#1288).
  Future<void> _showCapCheckFailedDialog() async {
    if (!mounted || _capDialogOpen || !_service.hasActiveSession) return;
    _capDialogOpen = true;
    bool retry = false;
    try {
      final l10n = AppLocalizations.of(context)!;
      retry = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(l10n.somethingWentWrong),
              content: Text(l10n.errorOccurred),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(l10n.endSession),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(l10n.retry),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      _capDialogOpen = false;
    }
    if (!mounted) return;
    if (retry) {
      if (_service.hasActiveSession) await _checkMidSessionCap();
      return;
    }
    // The session may have ended while the dialog was open.
    if (!_service.hasActiveSession) return;
    final endResult = await _service.completeSession();
    if (endResult.isFailure) {
      _logger.w('Failed to end session after cap check failure', endResult.error);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.failedToSaveSession(endResult.error ?? ''))),
        );
      }
      return;
    }
    if (mounted) setState(() {});
  }

  void _onTick(int elapsedMs) {
    if (mounted) {
      setState(() {});
      if (elapsedMs - _lastMidSessionCapCheckMs >= msPerMinute) {
        _lastMidSessionCapCheckMs = elapsedMs;
        _checkMidSessionCap();
      }
    }
  }

  /// The mid-session cap checkpoint belongs to one session only:
  /// [StudyTimerService] resets elapsed to 0 for every new session, so a
  /// checkpoint left over from the previous session would suppress the
  /// guard until the new session overtook it (#1561).
  void _resetMidSessionCapCheck() {
    _lastMidSessionCapCheckMs = 0;
  }

  void _startBreakTimer() {
    _breakTimer?.cancel();
    _breakTimer = Timer.periodic(Timeouts.second, (_) {
      if (!mounted) return;
      setState(() {
        _breakRemaining--;
      });
      if (_breakRemaining <= 0) {
        _endBreak(expired: true);
      }
    });
  }

  Future<void> _loadStats() async {
    try {
      // The Focus tab card is titled "Focus Time", so it must count only
      // focus sessions — matching the dashboard focus card (#2686,
      // canonical-study-time redirect: explicit required type).
      final statsResult = await _service.getTodayStats(type: SessionType.focus);
      final weeklyResult =
          await _service.getWeeklyDurationMs(type: SessionType.focus);
      // Filter by type in the service, before its 10-row limit: filtering
      // here after the limit hid older focus sessions behind newer
      // non-focus ones (#3395).
      final recentResult =
          await _service.getRecentSessions(type: SessionType.focus);
      if (statsResult.isFailure || weeklyResult.isFailure || recentResult.isFailure) {
        _logger.w(
          'Failed to load stats',
          statsResult.error ?? weeklyResult.error ?? recentResult.error,
        );
        if (mounted) {
          setState(() => _statsError = true);
        }
        return;
      }
      final stats = statsResult.data ?? <String, dynamic>{};
      final weekly = weeklyResult.data ?? 0;
      final recent = recentResult.data ?? [];
      if (mounted) {
        setState(() {
          _todayStats = stats;
          _weeklyMs = weekly;
          _recentSessions = recent;
          // A failed read is an error, not zero minutes or an empty list.
          _statsError = statsResult.isFailure ||
              weeklyResult.isFailure ||
              recentResult.isFailure;
        });
      }
    } catch (e) {
      _logger.w('Failed to load stats', e);
      if (mounted) {
        setState(() => _statsError = true);
      }
    }
  }

  /// Daily-cap gate for [_startFocus] (#1795). Returns true when the
  /// session may start. A failed cap/remaining read is never treated
  /// as "no cap": it is logged and falls back to
  /// [StudyTimerService.isDailyCapReached], and if that check also
  /// fails the start is blocked with the reason shown to the user
  /// instead of silently starting past the overwork guard.
  Future<bool> _confirmDailyCapAllowsStart() async {
    final capResult = await _service.getDailyCapMinutes();
    if (capResult.isFailure) {
      _logger.w(
        'Failed to read daily cap before starting session; '
        'falling back to isDailyCapReached check',
        capResult.error,
      );
      return _confirmViaDailyCapReached();
    }
    final capMinutes = capResult.data ?? 0;
    if (capMinutes <= 0) return true;

    final remainingResult = await _service.getRemainingDailyCapMinutes();
    if (remainingResult.isFailure) {
      _logger.w(
        'Failed to read remaining daily cap before starting session; '
        'falling back to isDailyCapReached check',
        remainingResult.error,
      );
      return _confirmViaDailyCapReached();
    }
    final remaining = remainingResult.data;
    // `null` means no cap is configured; a negative remaining means the
    // student is already over the cap and must still be warned (#1457).
    if (remaining == null || _selectedMinutes <= remaining) return true;
    // Negative remaining is "already over": show it as 0 minutes left
    // instead of a confusing negative number in the dialog.
    return _showDailyCapWarning(remaining < 0 ? 0 : remaining);
  }

  Future<bool> _confirmViaDailyCapReached() async {
    final reachedResult = await _service.isDailyCapReached(_selectedMinutes);
    if (reachedResult.isFailure) {
      _logger.w(
        'Failed to check daily cap before starting session; blocking start',
        reachedResult.error,
      );
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorStartingSession(reachedResult.error ?? ''))),
        );
      }
      return false;
    }
    if (reachedResult.data != true) return true;
    // The reached check already decided the selected duration exceeds
    // the cap; the exact remaining minutes are unknown on this path,
    // so warn with 0 remaining rather than silently starting (#1795).
    return _showDailyCapWarning(0);
  }

  Future<bool> _showDailyCapWarning(int remaining) async {
    if (!mounted) return false;
    final l10n = AppLocalizations.of(context)!;
    final continueAnyway = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.dailyCapWarningTitle),
        content: Text(l10n.dailyCapWarningBody(_selectedMinutes, remaining)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.continueAnyway),
          ),
        ],
      ),
    );
    return continueAnyway == true;
  }

  Future<void> _startFocus() async {
    if (_starting) return;
    _starting = true;
    if (mounted) setState(() {});
    try {
      if (!await _confirmDailyCapAllowsStart()) return;
      // The route may be gone by now (back during the cap reads): starting
      // a session would leave it ticking with no UI (#2377).
      if (!mounted) return;

      final effectiveSubjectId = _selectedSubjectId.isNotEmpty
          ? _selectedSubjectId
          : widget.preselectedSubjectId;
      // The preselected topic belongs to the preselected subject; once the
      // user picks another subject it must not be attached to the session
      // (#2385).
      final topicId = widget.preselectedTopicId != null &&
              effectiveSubjectId == widget.preselectedSubjectId
          ? widget.preselectedTopicId
          : null;
      // Per-student stats and exports key off Session.studentId, so an
      // empty id silently excludes every focus-timer session (#1548).
      // Resolve it like the rest of the screen: use the sync value and
      // await the provider only while it has not loaded yet.
      final studentId = await ref.requireStudentId();
      if (!mounted) return;
      final result = await _service.startSession(
        plannedDurationMinutes: _selectedMinutes,
        type: SessionType.focus,
        studentId: studentId,
        subjectId: effectiveSubjectId,
        topicId: topicId,
      );
      if (!mounted) {
        // The screen was popped while startSession was in flight; the
        // service already owns a ticking session, so cancel it (#2377).
        if (_service.hasActiveSession) {
          final cancelResult = await _service.cancelSession();
          if (cancelResult.isFailure) {
            _logger.w(
              'Failed to cancel session started after the focus screen was popped',
              cancelResult.error,
            );
          }
        }
        return;
      }
      if (result.isFailure) {
        _logger.w('Failed to start focus session', result.error);
        if (mounted) {
          final l10n = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorStartingSession(result.error ?? ''))),
          );
        }
        return;
      }
      // A fresh session restarts elapsed at 0; drop the previous
      // session's cap checkpoint so the mid-session guard can fire again
      // (#1561).
      _resetMidSessionCapCheck();
      if (_sessionType != FocusSessionType.freeFocus) {
        await _captureMasteryBefore();
      }
      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      _logger.w('Failed to start focus session', e);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorStartingSession('$e'))),
        );
      }
    } finally {
      _starting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _captureMasteryBefore() async {
    // Clear any previous session's baselines up front: if this capture
    // fails, deltas must be skipped (no topic is present in both maps)
    // rather than computed against stale values from an earlier
    // session (#1619, #2645).
    _masteryBeforeValues = {};
    _masteryBeforeUnavailable = false;
    try {
      final studentId = await ref.requireStudentId();
      final masteryService = ref.read(masteryGraphServiceProvider);
      // Snapshot ALL topics, not only weak ones: a topic that starts
      // above the weak threshold can regress during practice, and its
      // delta would be lost if the baseline only held weak topics
      // (#1619).
      final allResult = await masteryService.getAllTopicMastery(studentId);
      if (allResult.isFailure) {
        _logger.w('Failed to capture mastery before values', allResult.error);
        _masteryBeforeUnavailable = true;
        return;
      }
      if (allResult.data != null) {
        final beforeValues = <String, double>{};
        for (final topic in allResult.data!) {
          beforeValues[topic.topicId] = topic.accuracy;
        }
        _masteryBeforeValues = beforeValues;
      } else {
        // Unknown, not empty: deltas must be omitted and surfaced (#1152).
        _masteryBeforeUnavailable = true;
      }
    } catch (e) {
      _masteryBeforeUnavailable = true;
      _logger.w('Failed to capture mastery before values', e);
    }
  }

  /// A hub launcher whose read failed: say so, rather than claiming there is
  /// nothing to study.
  void _showLaunchError(AppLocalizations l10n, String what, Object? error) {
    _logger.w(what, error);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.somethingWentWrong)),
    );
  }

  Future<void> _startWeakAreasPractice() async {
    if (_hubLaunching || _subjects.isEmpty) return;
    // Synchronous latch: both hub launchers await mastery/question reads
    // before pushing, and a double tap would otherwise stack duplicate
    // practice routes (#2386).
    _hubLaunching = true;
    if (mounted) setState(() {});
    final l10n = AppLocalizations.of(context)!;
    var studentId = '';
    try {
      studentId = await ref.requireStudentId();
      final masteryService = ref.read(masteryGraphServiceProvider);
      final weakResult = await masteryService.getWeakTopics(studentId);
      if (weakResult.isFailure) {
        _showLaunchError(
            l10n, 'Failed to start weak-areas practice', weakResult.error);
        return;
      }
      if (weakResult.data == null || weakResult.data!.isEmpty) {
        // Praise needs a reason: without an answer nothing is known yet.
        final states = await masteryService.getAllTopicMastery(studentId);
        final unknown = states.data?.isEmpty ?? false;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                unknown ? l10n.noAnswersForWeakAreas : l10n.noWeakAreasFound,
              ),
            ),
          );
        }
        return;
      }
      final weakTopicIds = weakResult.data!.map((s) => s.topicId).toSet();
      final questionRepo = ref.read(questionRepositoryProvider);
      final allResult = await questionRepo.getAll();
      if (allResult.isFailure) {
        _showLaunchError(
            l10n, 'Failed to start weak-areas practice', allResult.error);
        return;
      }
      final allQuestions = allResult.data ?? [];
      final weakQuestions = allQuestions.where((q) => weakTopicIds.contains(q.topicId)).toList();
      if (weakQuestions.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.noWeakAreasQuestions)),
          );
        }
        return;
      }
      // One practice session accepts one subjectId, so group the weak
      // questions per subject and run each group with its exact ids;
      // otherwise the session loads every question of the subject and
      // weak topics in other subjects are never practised.
      final bySubject = <String, List<Question>>{};
      for (final question in weakQuestions) {
        (bySubject[question.subjectId] ??= []).add(question);
      }
      for (final entry in bySubject.entries) {
        if (!mounted) return;
        await Navigator.pushNamed(context, AppRoutes.practiceSession,
          arguments: PracticeSessionArgs(
            subjectId: entry.key,
            questionCount: entry.value.length,
            orderedQuestionIds: entry.value.map((q) => q.id).toList(),
          ),
        );
      }
      if (mounted) {
        // The practice screen persisted a session: refresh both the due
        // counts and the summary stats so they are not stale on return
        // (#622).
        _loadDueCounts();
        await _loadStats();
      }
    } catch (e) {
      _showLaunchError(l10n, 'Failed to start weak-areas practice', e);
    } finally {
      _hubLaunching = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _startSpacedRepetition(Subject subject) async {
    if (_hubLaunching) return;
    _hubLaunching = true;
    if (mounted) setState(() {});
    final l10n = AppLocalizations.of(context)!;
    final srService = ref.read(spacedRepetitionServiceProvider);
    try {
      final result = await srService.getPracticeQuestions(subject.id);
      if (result.isFailure) {
        _showLaunchError(
            l10n, 'Failed to start spaced repetition', result.error);
        return;
      }
      if (result.data == null || result.data!.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.noReviewsScheduled)),
          );
        }
        return;
      }
      if (mounted) {
        await Navigator.pushNamed(context, AppRoutes.practiceSession,
          arguments: PracticeSessionArgs(
            subjectId: subject.id,
            questionCount: result.data!.length,
            isSpacedRepetition: true,
          ),
        );
        // The practice screen persisted a session: refresh both the due
        // counts and the summary stats so they are not stale on return
        // (#622).
        _loadDueCounts();
        await _loadStats();
      }
    } catch (e) {
      _logger.w('Failed to start spaced repetition session', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.noQuestionsAvailable)),
        );
      }
    } finally {
      _hubLaunching = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _breakTimer?.cancel();
    _service.removeOnSessionComplete(_onSessionComplete);
    _service.removeOnTick(_onTick);
    super.dispose();
  }

  Future<bool> _onWillPop() async {
    // A start is in flight: block the pop instead of tearing the screen
    // down while the session is being created (#2377).
    if (_starting) return false;
    if (!_service.hasActiveSession) return true;
    final l10n = AppLocalizations.of(context)!;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.confirmExitFocus),
        content: Text(l10n.confirmExitFocusBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.stay),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.endSession),
          ),
        ],
      ),
    );
    if (result == true) {
      if (!mounted) return false;
      // The ticker may have auto-completed the session while the exit
      // dialog was open (#2670); there is nothing left to cancel, so
      // exit without surfacing a spurious No_active_session error.
      if (!_service.hasActiveSession) {
        setState(() {});
        return true;
      }
      final cancelResult = await _service.cancelSession();
      if (!mounted) return true;
      if (cancelResult.isFailure) {
        // Session ended between the check above and cancel completing;
        // only surface the error when a cancel was actually attempted
        // against a still-active session.
        if (!_service.hasActiveSession) {
          setState(() {});
          return true;
        }
        final errorL10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(errorL10n.failedToSaveSession(cancelResult.error ?? ''))),
        );
        return false;
      }
      _resetMidSessionCapCheck();
      setState(() {});
      await _loadStats();
    }
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    ref.listen(subjectsRevisionProvider, (_, _) => _loadInitialData());
    ref.listen(endedFocusBreakProvider, (_, ended) => _onBreakEnded(ended));
    // A hidden tab that was never visited reads no settings yet (#3516).
    if (_initializationStarted) {
      ref.listen(
        settingsProvider.select((s) => s.sessionDurationMinutes),
        (_, minutes) {
          // A changed default length reaches the open setup, but never a
          // running session or a length this page was opened with (#4057).
          if (widget.defaultDurationMinutes != null ||
              minutes <= 0 ||
              _service.hasActiveSession) {
            return;
          }
          setState(() => _selectedMinutes = minutes.clamp(1, 180));
        },
      );
    }
    ref.listen(shellTabProvider, (_, tab) {
      if (tab == ShellTab.focus && _withQuestions != null) _loadDueCounts();
    });
    // Chip label (#857): show the topic title, never the raw topic id;
    // fall back to the plain label when no title was carried along.
    final rawTopicTitle = widget.preselectedTopicTitle;
    final topicTitle = (rawTopicTitle != null &&
            rawTopicTitle.normalized.isNotEmpty)
        ? rawTopicTitle.trim()
        : null;

    if (!_initialized) {
      return Scaffold(
        appBar: AppBar(title: N77Head(l10n.focusMode)),
        body: const LoadingIndicator(),
      );
    }

    final roomy = hasRoomBehind(context);

    return PopScope(
      // An in-flight start must not be popped: startSession would keep
      // ticking with no UI behind the route (#2377).
      canPop: !_starting && !_service.hasActiveSession,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final shouldPop = await _onWillPop();
        if (shouldPop && mounted) {
          navigator.pop();
        }
      },
      child: Scaffold(
      appBar: AppBar(
        titleSpacing: roomy ? ResponsiveUtils.screenPadding(context).left : null,
        // The page goes by the name its tab has.
        title: N77Head(roomy ? l10n.focusTab : l10n.focusMode),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip: l10n.help,
            onPressed: () => showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(l10n.focusMode),
                content: Text(l10n.focusFirstVisitHelp),
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(l10n.gotIt),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadStats,
            tooltip: l10n.refreshStats,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
          children: [
            if (_showOnboarding) ...[
              _buildOnboardingCard(l10n),
              const SizedBox(height: 12),
            ],
            if (roomy) _buildModeTabs(l10n) else _buildModeToggle(cs, l10n),
            if (widget.preselectedTopicId != null || widget.preselectedSubjectId != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Card(
                  margin: EdgeInsets.zero,
                  color: cs.primaryContainer.withValues(alpha: 0.5),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.school, size: 14, color: cs.onPrimaryContainer),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            topicTitle != null
                                ? l10n.lessonPracticeWithTopic(topicTitle)
                                : l10n.lessonPractice,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            _changing(
              roomy,
              _inBreak && _completedSession != null
                  ? ('break', _buildBreakView(theme, cs, l10n))
                  : _service.hasActiveSession
                  ? ('session', _buildActiveSessionView(theme, l10n))
                  : _inlinePracticeActive
                  ? ('practice', _buildInlinePracticeView(theme, cs, l10n))
                  : !_studyMode
                  ? ('setup', _buildSetupView(theme, l10n))
                  : ('hub', _buildStudyHubView(theme, cs, l10n)),
            ),
            const SizedBox(height: 24),
            if (_statsError)
              _buildStatsError(theme, cs, l10n)
            else
              SessionSummaryCard(
                todayStats: _todayStats,
                weeklyMs: _weeklyMs,
                recentSessions: _recentSessions,
                lastPracticeSession: _lastFocusSession,
                topicTitles:
                    ref.watch(topicTitlesProvider).valueOrNull ?? const {},
              ),
            if (_focusStorageError) ...[
              const SizedBox(height: 12),
              _buildFocusStorageError(theme, cs, l10n),
            ],
          ],
            ),
          ),
        ),
      ),
    ),
    );
  }

  /// Lets the old panel go before the new one comes, and what lies below
  /// moves to its new place. Only the 1999 interface does so.
  Widget _changing(bool moves, (String, Widget) panel) {
    final (name, child) = panel;
    if (!moves || MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        reverseDuration: const Duration(milliseconds: 120),
        switchInCurve: const Interval(0.38, 1, curve: Curves.easeOut),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            // The one that goes takes no space any more. It is wrapped like
            // the one that comes, so that it stays the same widget.
            for (final (layer, gone) in [
              for (final old in previous) (old, true),
              if (current != null) (current, false),
            ])
              Positioned(
                key: layer.key,
                left: gone ? 0 : null,
                right: gone ? 0 : null,
                top: gone ? 0 : null,
                child: IgnorePointer(
                  ignoring: gone,
                  child: ExcludeSemantics(excluding: gone, child: layer),
                ),
              ),
          ],
        ),
        child: KeyedSubtree(key: ValueKey(name), child: child),
      ),
    );
  }

  /// The help in one line, which opens when somebody wants to read it: the
  /// page is for starting.
  Widget _buildHelpLine(N77Style style, AppLocalizations l10n) {
    final text = Theme.of(context).textTheme;
    return N77Panel(
      style: style,
      color: style.signal.withValues(alpha: 0.08),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              expanded: _helpOpen,
              child: InkWell(
                onTap: () => setState(() => _helpOpen = !_helpOpen),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 0, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 20,
                        color: style.signalText,
                      ),
                      Expanded(
                        child: Text(
                          _helpOpen
                              ? l10n.focusFirstVisitHelp
                              : l10n.focusFirstVisitShort,
                          maxLines: _helpOpen ? null : 1,
                          overflow: _helpOpen ? null : TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(height: 1.45),
                        ),
                      ),
                      Icon(
                        _helpOpen ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                        color: style.textSoft,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            tooltip: l10n.gotIt,
            onPressed: _dismissOnboarding,
          ),
        ],
      ),
    );
  }

  bool _helpOpen = false;

  Widget _buildOnboardingCard(AppLocalizations l10n) {
    if (N77Style.maybeOf(context) case final city?) {
      return _buildHelpLine(city, l10n);
    }
    return Card(
      margin: EdgeInsets.zero,
      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, size: 20, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.focusMode,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: AppWeight.emphasis),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: l10n.close,
                  onPressed: _dismissOnboarding,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l10n.focusFirstVisitHelp,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonalIcon(
                style: AppTheme.tonalButtonStyle(context),
                onPressed: _dismissOnboarding,
                icon: const Icon(Icons.check, size: 18),
                label: Text(l10n.gotIt),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _modeLocked =>
      _service.hasActiveSession || _inBreak || _inlinePracticeActive;

  /// Both modes by name, the timer first.
  Widget _buildModeTabs(AppLocalizations l10n) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: false, label: Text(l10n.focus)),
        ButtonSegment(value: true, label: Text(l10n.practice)),
      ],
      selected: {_studyMode},
      onSelectionChanged: _modeLocked
          ? null
          : (picked) => setState(() => _pickedStudyMode = picked.single),
    ),
  );

  Widget _buildModeToggle(ColorScheme cs, AppLocalizations l10n) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _studyMode ? Icons.menu_book_outlined : Icons.timer_outlined,
                  size: 20,
                  color: cs.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _studyMode ? l10n.practice : l10n.focus,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Semantics(
                  // Announce the mode shown in the header; the old label
                  // was swapped, and the extra button flag duplicated the
                  // Switch's own toggle semantics (#2161).
                  label: _studyMode ? l10n.practice : l10n.focus,
                  child: Switch(
                    value: _studyMode,
                    // Inline practice wins over both body branches, so
                    // flipping the toggle while it is active would change
                    // nothing visible (#2160).
                    onChanged: _modeLocked
                        ? null
                        : (v) => setState(() => _pickedStudyMode = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _studyMode ? l10n.inlinePracticeSubtitle : l10n.timerOnlyDescription,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStudyHubView(ThemeData theme, ColorScheme cs, AppLocalizations l10n) {
    if (_subjectsError) {
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.error_outline, size: 48, color: cs.error),
              const SizedBox(height: 16),
              Text(l10n.somethingWentWrong, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(l10n.errorOccurred,
                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  setState(() => _subjectsError = false);
                  _loadSubjects();
                },
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    if (_subjects.isEmpty) {
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.school_outlined, size: 48, color: cs.primary.withValues(alpha: 0.5)),
              const SizedBox(height: 16),
              Text(l10n.noSubjectsYet, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(l10n.addSubjectsAndQuestionsToStartPracticing,
                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  await Navigator.pushNamed(context, AppRoutes.subjectSelection);
                  if (!mounted) return;
                  await _loadSubjects();
                  await _loadDueCounts();
                },
                icon: const Icon(Icons.add),
                label: Text(l10n.addSubject),
              ),
            ],
          ),
        ),
      );
    }

    final totalDue = _dueCounts.values.fold(0, (a, b) => a + b);
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (archive != null || city != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: city == null ? 24 : 10,
            children: [
              for (final (value, label) in [
                ('$totalDue', l10n.dueForReview),
                ('${_subjects.length}', l10n.subjects),
              ])
                Expanded(
                  child: MergeSemantics(
                    child: archive != null
                        ? R99Figure(style: archive, value: value, label: label)
                        : N77Figure(style: city!, value: value, label: label),
                  ),
                ),
            ],
          )
        else
          Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: ResponsiveUtils.cardPadding(context),
            child: Row(
              children: [
                Expanded(child: _buildStatItem(theme, Icons.schedule, '$totalDue', l10n.dueForReview)),
                Container(
                  width: 1,
                  height: 56,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                Expanded(child: _buildStatItem(theme, Icons.book, '${_subjects.length}', l10n.subjects)),
              ],
            ),
          ),
        ),
        if (_dueCountsError)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(Icons.error_outline, size: 16, color: cs.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(l10n.errorOccurred, style: theme.textTheme.bodySmall?.copyWith(color: cs.error)),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() => _dueCountsError = false);
                    _loadDueCounts();
                  },
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(l10n.retry, style: theme.textTheme.labelSmall),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        _buildPracticeOptionsCard(theme, l10n),
        const SizedBox(height: 8),
        Text(l10n.yourSubjects, style: theme.textTheme.titleMedium?.copyWith(fontWeight: AppWeight.emphasis)),
        const SizedBox(height: 8),
        if (archive != null)
          for (final (index, subject) in _subjects.indexed)
            _buildSubjectEntry(archive, l10n, index + 1, subject)
        else if (city != null)
          for (final subject in _subjects) _buildSubjectKey(city, l10n, subject)
        else
          ..._subjects.map((subject) => _buildSubjectPracticeCard(theme, cs, l10n, subject)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: !_hubLaunching && _subjects.any((s) => (_dueCounts[s.id] ?? 0) > 0)
                    ? () => _startSpacedRepetition(_subjects.firstWhere((s) => (_dueCounts[s.id] ?? 0) > 0))
                    : null,
                icon: const Icon(Icons.replay, size: 18),
                label: Text(l10n.spacedRepetition, style: theme.textTheme.labelMedium),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: !_hubLaunching && _subjects.isNotEmpty ? _startWeakAreasPractice : null,
                icon: const Icon(Icons.psychology_outlined, size: 18),
                label: Text(l10n.weakAreas, style: theme.textTheme.labelMedium),
              ),
            ),
          ],
        ),
        if (totalDue > 0) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _startAllSubjectsInlinePractice(),
              icon: const Icon(Icons.interests, size: 18),
              label: Text(l10n.reviewDueQuestions, style: theme.textTheme.labelMedium),
            ),
          ),
        ],
      ],
    );
  }

  /// Specific, retryable error for an unavailable focus-session storage box
  /// (#2701) — distinct from a generic save failure.
  Widget _buildFocusStorageError(ThemeData theme, ColorScheme cs, AppLocalizations l10n) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Icon(Icons.save_outlined, size: 32, color: cs.error),
            const SizedBox(height: 8),
            Text(l10n.focusStorageUnavailable, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(l10n.focusStorageUnavailableBody,
                style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _focusStorageRetrying ? null : _retryFocusStorage,
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsError(ThemeData theme, ColorScheme cs, AppLocalizations l10n) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: 32, color: cs.error),
            const SizedBox(height: 8),
            Text(l10n.somethingWentWrong, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(l10n.errorOccurred,
                style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () {
                setState(() => _statsError = false);
                _loadStats();
              },
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(ThemeData theme, IconData icon, String value, String label) {
    final cs = theme.colorScheme;
    // MergeSemantics merges the visible value + label texts into one
    // announcement (#1757); the icon must not contribute a second copy
    // of the label, so it is excluded from semantics.
    return MergeSemantics(
      child: Column(children: [
        ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: cs.primary, size: 22),
          ),
        ),
        const SizedBox(height: 8),
        Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: AppWeight.emphasis)),
        Text(label, style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant)),
      ]),
    );
  }

  Widget _buildSubjectEntry(
    R99Style style,
    AppLocalizations l10n,
    int order,
    Subject subject,
  ) {
    final due = _dueCounts[subject.id] ?? 0;
    return Semantics(
      button: true,
      child: R99LedgerRow(
        style: style,
        order: order,
        cloth: ColorUtils.stringToColor(subject.color),
        title: subject.name,
        subtitle: Text(
          _practiceState(l10n, subject),
        ),
        trailing: due == 0
            ? null
            : Text(
                '$due',
                style: R99Figure.valueStyle(
                  context,
                  style,
                ).apply(color: style.accentText, fontSizeFactor: 0.76),
              ),
        onTap: () => _showPracticeOptions(subject),
      ),
    );
  }

  Widget _buildSubjectKey(
    N77Style style,
    AppLocalizations l10n,
    Subject subject,
  ) {
    final due = _dueCounts[subject.id] ?? 0;
    final color = ColorUtils.stringToColor(subject.color);
    return Semantics(
      button: true,
      child: N77Row(
        style: style,
        leading: N77Tile(
          style: style,
          icon: subject.icon,
          fill: color,
          color: ColorUtils.contrastingTextColor(color),
        ),
        title: subject.name,
        subtitle: Text(_practiceState(l10n, subject)),
        trailing: due == 0 ? null : N77Count(style: style, value: '$due'),
        onTap: () => _showPracticeOptions(subject),
      ),
    );
  }

  String _practiceState(AppLocalizations l10n, Subject subject) {
    final due = _dueCounts[subject.id] ?? 0;
    if (due > 0) return l10n.dueQuestionsCount(due);
    return _withQuestions?.contains(subject.id) ?? true
        ? l10n.readyForPractice
        : l10n.noQuestions;
  }

  Widget _buildSubjectPracticeCard(ThemeData theme, ColorScheme cs, AppLocalizations l10n, Subject subject) {
    final due = _dueCounts[subject.id] ?? 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: AppRadius.circularMd,
          onTap: () => _showPracticeOptions(subject),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: ColorUtils.stringToColor(subject.color)
                      .withValues(alpha: 0.18),
                  child: Icon(Icons.menu_book,
                      color: ColorUtils.stringToColor(subject.color), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(subject.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: AppWeight.title)),
                      const SizedBox(height: 2),
                      Text(
                        _practiceState(l10n, subject),
                        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (due > 0) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: AppRadius.circularMd,
                    ),
                    child: Text(
                      '$due',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onPrimaryContainer,
                        fontWeight: AppWeight.title,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                DirectionalChevron(color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _lacksQuestions(Subject subject) =>
      _withQuestions?.contains(subject.id) == false;

  Future<void> _showPracticeOptions(Subject subject) async {
    final l10n = AppLocalizations.of(context)!;
    final roomy = hasRoomBehind(context);
    // Some may have been made elsewhere since the last look.
    if (roomy && _lacksQuestions(subject)) await _loadDueCounts();
    if (!mounted) return;
    if (roomy && _lacksQuestions(subject)) {
      // Every way from here would end on an empty page.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.noQuestionsAvailable),
          action: SnackBarAction(
            label: l10n.uploadMaterials,
            onPressed: () {
              if (mounted) Navigator.pushNamed(context, AppRoutes.upload);
            },
          ),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(subject.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.emphasis)),
            ),
            ListTile(
              leading: const Icon(Icons.quickreply),
              // The kind that is chosen above is the one that starts.
              title: Text(
                roomy
                    ? _labelForSessionType(_sessionType, l10n)
                    : l10n.quickPractice,
              ),
              subtitle: Text(l10n.inlinePracticeSubtitle),
              onTap: () {
                Navigator.pop(ctx);
                _startInlinePractice(subject);
              },
            ),
            ListTile(
              leading: const Icon(Icons.replay),
              title: Text(l10n.spacedRepetition),
              subtitle: Text(l10n.dueForReviewSubtitle),
              onTap: () {
                Navigator.pop(ctx);
                _startSpacedRepetition(subject);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _startInlinePractice(Subject subject) async {
    // Snapshot pre-practice mastery so the completion summary reports a real
    // delta instead of the topic's absolute accuracy.
    await _captureMasteryBefore();
    if (!mounted) return;
    setState(() {
      _savingSummary = false;
      _hasRecordedInlineActivity = false;
      _inlinePracticeActive = true;
      _inlinePracticeSubject = subject;
      _inlinePracticeStartedAt = DateTime.now();
      // The subject sheet starts from the chip selection, never the
      // spaced-repetition override used by Review due questions (#2196).
      _inlinePracticeTypeOverride = null;
      _inlinePracticePendingSummary = null;
    });
  }

  Future<void> _startAllSubjectsInlinePractice() async {
    await _captureMasteryBefore();
    if (!mounted) return;
    setState(() {
      _savingSummary = false;
      _hasRecordedInlineActivity = false;
      _inlinePracticeActive = true;
      _inlinePracticeSubject = null;
      _inlinePracticeStartedAt = DateTime.now();
      // The button promises due questions: force spaced repetition for
      // this run regardless of the selected chip (#2196).
      _inlinePracticeTypeOverride = FocusSessionType.spacedRepetition;
      _inlinePracticePendingSummary = null;
    });
  }

  /// The practice reached its summary; remember the result Close would
  /// persist so a header X closes it through the same path (#2198).
  void _onInlinePracticeSummaryShown(
      int correct, int total, Map<String, TopicAccuracy> perTopic) {
    _inlinePracticePendingSummary =
        (correct: correct, total: total, perTopic: perTopic);
  }

  Future<void> _closeInlinePracticeFromHeader() async {
    final pending = _inlinePracticePendingSummary;
    if (pending != null && !_savingSummary) {
      // Completed practice: the X must not drop the FocusSession that
      // Close would persist, and must not persist a second one (#2198).
      await _onInlinePracticeComplete(
          pending.correct, pending.total, pending.perTopic);
      return;
    }
    setState(() {
      _inlinePracticeActive = false;
      _inlinePracticeSubject = null;
      _inlinePracticeStartedAt = null;
      _inlinePracticeTypeOverride = null;
      _inlinePracticePendingSummary = null;
      // The baseline belongs to this practice only: closing early must
      // not leave it for a later session (#619).
      _masteryBeforeValues = {};
    });
  }

  /// Question count for the current inline practice run. All-subjects review
  /// asks for at least [_allSubjectsMinQuestionCount] questions, but that is a
  /// per-run value: the user's chip selection ([_inlinePracticeQuestionCount])
  /// is never mutated, so the next quick practice keeps their choice (#1624).
  int get _effectiveInlinePracticeQuestionCount {
    if (_inlinePracticeSubject != null) return _inlinePracticeQuestionCount;
    return _inlinePracticeQuestionCount < _allSubjectsMinQuestionCount
        ? _allSubjectsMinQuestionCount
        : _inlinePracticeQuestionCount;
  }

  Future<void> _onInlinePracticeComplete(int correct, int total, Map<String, TopicAccuracy> perTopic) async {
    // Synchronous guard, set before any await (mirrors _starting): a
    // second Close tap while the summary is being computed/saved must
    // not re-enter, double-persist a FocusSession, or recompute the
    // mastery delta from the already-consumed baseline (#2700).
    if (_savingSummary) return;
    _savingSummary = true;
    // Snapshot the practice window, subject and baseline before any
    // await: the X button can clear the live fields mid-completion, and
    // reading them afterwards would persist a 0-minute, subject-less
    // session (#1620).
    final startedAt = _inlinePracticeStartedAt ?? DateTime.now();
    final practicedSubject = _inlinePracticeSubject;
    final practicedSessionType = _inlinePracticeTypeOverride ?? _sessionType;
    final masteryBefore = Map<String, double>.of(_masteryBeforeValues);
    final masteryBeforeKnown = !_masteryBeforeUnavailable;
    var studentId = '';
    // Capture every provider-backed dependency synchronously, while the
    // widget is alive: awaiting them later must not touch a disposed
    // ref when the user pops the screen mid-completion (#1620). The
    // student-id future only awaits the async load when the sync value
    // is still empty (#765).
    final studentIdFuture = ref.requireStudentId();
    final masteryService = ref.read(masteryGraphServiceProvider);
    final focusSessionRepoFuture = ref.read(focusSessionRepositoryProvider.future);
    final now = DateTime.now();
    final accuracy = total > 0 ? correct / total : 0.0;

    Map<String, double> masteryChanges = {};
    Map<String, TopicPerformance> topicBreakdown = {};
    // Whether the before/after mastery snapshots are complete enough to
    // publish deltas. A failed capture is "unknown", never an empty
    // success (#1152).
    var masteryMeasured = masteryBeforeKnown;

    try {
      studentId = await studentIdFuture;

      if (!masteryBeforeKnown) {
        // Baseline capture failed: there is no honest delta to report,
        // so report none (#2645) and surface the unknown state (#1152).
        _logger.w('Mastery baseline unavailable; skipping mastery delta');
        masteryMeasured = false;
      } else {
        // Read every topic state, not just the still-weak list: a topic
        // that improved out of the weak list would otherwise be dropped,
        // and a topic without a baseline must not be reported as a
        // full-accuracy delta from an invented 0.0 (#1619, #2645).
        final allMastery = await masteryService.getAllTopicMastery(studentId);
        if (allMastery.isFailure || allMastery.data == null) {
          _logger.w('Failed to read mastery states for delta', allMastery.error);
          masteryMeasured = false;
        } else {
          final afterValues = <String, double>{
            for (final topic in allMastery.data!) topic.topicId: topic.accuracy,
          };
          for (final entry in masteryBefore.entries) {
            final afterValue = afterValues[entry.key];
            // Only report a delta when both readings are real.
            if (afterValue == null) continue;
            masteryChanges[entry.key] = afterValue - entry.value;
          }
        }
      }

      // The breakdown is built after the mastery deltas exist so each topic
      // row carries its delta (#1432): PracticePerformanceCard hides a 0.0
      // delta, so a breakdown built before the deltas made the per-topic
      // delta unreachable for every real session.
      for (final entry in perTopic.entries) {
        final topicId = entry.key;
        final topicAcc = entry.value;
        topicBreakdown[topicId] = TopicPerformance(
          topicId: topicId,
          correct: topicAcc.correct,
          total: topicAcc.total,
          accuracyPercent: topicAcc.accuracyPercent,
          masteryDelta: masteryChanges[topicId] ?? 0.0,
        );
      }
    } catch (e) {
      masteryMeasured = false;
      _logger.w('Failed to compute mastery changes', e);
    }
    // Non-silent unknown state (#1152): when either snapshot failed the
    // deltas are omitted (never fabricated) and the student is told the
    // measurement was unavailable instead of seeing an empty success.
    if (!masteryMeasured) {
      _logger.w('Mastery changes unavailable this session: a before/after snapshot failed; deltas omitted');
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.masteryChangesUnavailable)),
        );
      }
    }
    // The before-snapshot is consumed: reset it so a later session cannot
    // reuse stale pre-practice values as its baseline.
    _masteryBeforeValues = {};

    // Persist first, regardless of widget lifetime: a completed practice
    // must be recorded exactly once even when the user pops the screen
    // during the awaits above (#1620).
    final focusSession = FocusSession(
      id: 'focus_${now.millisecondsSinceEpoch}',
      studentId: studentId,
      startTime: startedAt,
      endTime: now,
      durationMinutes: now.difference(startedAt).inMinutes,
      questionsAnswered: total,
      correctAnswers: correct,
      accuracy: accuracy,
      subjectIds: practicedSubject != null
          ? <String>[practicedSubject.id]
          : const <String>[],
      masteryChanges: masteryChanges,
      sessionType: practicedSessionType,
      topicBreakdown: topicBreakdown,
    );

    var saved = false;
    try {
      final repo = await focusSessionRepoFuture;
      final saveResult = await repo.save(focusSession);
      if (saveResult.isFailure) {
        _logger.w('Failed to persist focus session', saveResult.error);
      } else {
        saved = true;
        await _unifyInlinePractice();
      }

      // Inline practice is plan activity too: the same questions answered in
      // the regular practice flow count toward adherence, so focus-mode
      // practice must not silently disappear from it (#2158).
      await _recordInlinePracticeActivity(studentId, total, startedAt, now);
    } on FocusSessionRepositoryInitException catch (e) {
      // Distinguish an unopened storage box from a real write error,
      // and offer the retry card instead of a generic save failure.
      _logger.w('Focus session storage unavailable', e);
      if (mounted) {
        setState(() => _focusStorageError = true);
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.focusStorageUnavailable)),
        );
      }
    } catch (e) {
      _logger.w('Failed to persist focus session', e);
    }

    if (!saved && mounted) {
      // Surface the failure with a retry: the session is never shown in
      // the summary until it actually persisted (#1165).
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.somethingWentWrong),
          action: SnackBarAction(
            label: l10n.retry,
            onPressed: () => _retrySaveFocusSession(focusSession),
          ),
        ),
      );
    }

    if (mounted) {
      setState(() {
        _inlinePracticeActive = false;
        _inlinePracticeSubject = null;
        _inlinePracticeStartedAt = null;
        _inlinePracticeTypeOverride = null;
        _inlinePracticePendingSummary = null;
        // Only publish a session that actually persisted: a failed save
        // must never render as the latest practice in the summary (#2018).
        if (saved) {
          _lastFocusSession = focusSession;
        }
      });
      await _loadDueCounts();
      if (saved) await _loadStats();
    }
    _savingSummary = false;
  }

  /// Focus time, history and the daily cap read the unified session store
  /// (#1724). A failure costs nothing: the next start copies the row.
  Future<void> _unifyInlinePractice() async {
    final result = await SessionMigrationService.unifyFocusRows();
    if (result.isFailure) {
      _logger.w('Inline practice is not in the history yet', result.error);
    }
  }

  /// Retries persisting a completed inline-practice session after a failed
  /// save. The summary card only shows the session once it persisted
  /// (#1165).
  Future<void> _retrySaveFocusSession(FocusSession session) async {
    if (!mounted) return;
    try {
      final repo = await ref.read(focusSessionRepositoryProvider.future);
      final saveResult = await repo.save(session);
      if (saveResult.isFailure) {
        _logger.w('Failed to persist focus session on retry', saveResult.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.somethingWentWrong),
            ),
          );
        }
        return;
      }
      await _unifyInlinePractice();
      if (mounted) {
        setState(() => _lastFocusSession = session);
        await _loadStats();
      }
    } catch (e) {
      _logger.w('Failed to persist focus session on retry', e);
    }
  }

  /// Records an inline-practice window as plan activity exactly once,
  /// mirroring the regular practice flow (which records actualQuestions and
  /// actualMinutes for the same work). Failures are logged, never swallowed.
  Future<void> _recordInlinePracticeActivity(
    String studentId,
    int totalQuestions,
    DateTime startedAt,
    DateTime endedAt,
  ) async {
    if (_hasRecordedInlineActivity) return;
    // Set before the first await: a retry/re-entry cannot double-record.
    _hasRecordedInlineActivity = true;
    if (studentId.isEmpty) {
      _logger.w('Inline practice adherence skipped: student id not resolved');
      return;
    }
    try {
      final elapsedMinutes = endedAt.difference(startedAt).inMinutes;
      final result = await ref.read(planOrchestratorProvider).recordActivity(
            studentId: studentId,
            actualMinutes: elapsedMinutes < 1 ? 1 : elapsedMinutes,
            actualQuestions: totalQuestions,
          );
      if (result.isFailure) {
        _logger.w('Failed to record inline practice adherence: ${result.error}');
      }
    } catch (e) {
      _logger.w('Failed to record inline practice adherence', e);
    }
  }

  Widget _buildBreakView(ThemeData theme, ColorScheme cs, AppLocalizations l10n) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          children: [
            Icon(Icons.self_improvement, size: ResponsiveUtils.emptyStateIconSize(context), color: cs.tertiary),
            const SizedBox(height: 16),
            // The heading is the view's only live region: its label is
            // constant while the countdown ticks, so the break is announced
            // once on mount instead of every second (#3349, #1376).
            Semantics(
              container: true,
              liveRegion: true,
              label: l10n.breakTime,
              child: ExcludeSemantics(
                child: Text(
                  l10n.breakTime,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: AppWeight.emphasis,
                    color: cs.tertiary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Semantics(
                container: true,
                // Readable on demand, never announced per tick (#3349).
                label: l10n.breakRemainingLabel(formatTimer(Duration(seconds: _breakRemaining), l10n: l10n)),
                child: ExcludeSemantics(
                  child: Text(
                    formatTimer(Duration(seconds: _breakRemaining), l10n: l10n),
                    style: theme.textTheme.displayLarge?.copyWith(
                      fontWeight: AppWeight.emphasis,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.sessionCompleted(_completedSession!.actualDurationMs ~/ msPerMinute),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _endBreak,
                    icon: const Icon(Icons.skip_next, size: 18),
                    label: Text(l10n.skip),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleCompleteAction() async {
    if (_timerActionInFlight) return;
    _timerActionInFlight = true;
    if (mounted) setState(() {});
    try {
      final result = await _service.completeSession();
      if (result.isFailure && mounted) {
        final completeL10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(completeL10n
                  .failedToSaveSession(result.error ?? ''))),
        );
      }
    } finally {
      _timerActionInFlight = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _handleCancelAction() async {
    if (_timerActionInFlight) return;
    _timerActionInFlight = true;
    if (mounted) setState(() {});
    final spent = Duration(milliseconds: _service.elapsedMs);
    try {
      final result = await _service.cancelSession();
      if (!mounted) return;
      if (result.isFailure) {
        final cancelL10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(cancelL10n
                  .failedToSaveSession(result.error ?? ''))),
        );
        return;
      }
      _resetMidSessionCapCheck();
      setState(() {});
      _loadStats();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.studyTimeSaved(
                formatDurationFromContext(context, spent),
              ),
            ),
          ),
        );
      }
    } finally {
      _timerActionInFlight = false;
      if (mounted) setState(() {});
    }
  }

  Widget _buildActiveSessionView(ThemeData theme, AppLocalizations l10n) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          children: [
            FocusTimerWidget(
              plannedDurationMinutes: _service.currentSession!.plannedDurationMinutes ?? 25,
              elapsedSeconds: _service.elapsedSeconds,
              isPaused: _service.isPaused,
              isActive: true,
              reduceMotion: ref.watch(settingsProvider).reduceMotion,
              // While a complete/cancel action is in flight its
              // callback is null (button disabled) and the handlers
              // below early-return, so a second tap cannot re-enter
              // and cancel/complete the session twice (#1151).
              onPause: _timerActionInFlight
                  ? null
                  : () => setState(() { _service.pauseSession(); }),
              onResume: _timerActionInFlight
                  ? null
                  : () => setState(() { _service.resumeSession(); }),
              onComplete: _timerActionInFlight ? null : _handleCompleteAction,
              onCancel: _timerActionInFlight ? null : _handleCancelAction,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlinePracticeView(ThemeData theme, ColorScheme cs, AppLocalizations l10n) {
    final subject = _inlinePracticeSubject;
    // Lesson practice (#2638): the preselected topic only narrows the
    // practice when the practiced subject is the one the lesson
    // preselected. Passing it for any other subject would silently serve
    // questions from an unrelated topic.
    final topicId = widget.preselectedTopicId != null &&
            subject != null &&
            subject.id == widget.preselectedSubjectId
        ? widget.preselectedTopicId
        : null;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.quickreply, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  // The header must name the strategy that actually loaded
                  // the questions (and is recorded on the saved session),
                  // not a hardcoded Quick Practice (#1879).
                  child: Text(subject != null
                      ? '${_labelForSessionType(_sessionType, l10n)} — ${subject.name}'
                      : l10n.reviewDueQuestions,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: AppWeight.title)),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: l10n.close,
                  onPressed: _closeInlinePracticeFromHeader,
                ),
              ],
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: InlinePracticeWidget(
                  subjectId: subject?.id,
                  topicId: topicId,
                  questionCount: _effectiveInlinePracticeQuestionCount,
                  sessionType: _inlinePracticeTypeOverride ?? _sessionType,
                  onSummaryShown: _onInlinePracticeSummaryShown,
                  onComplete: _onInlinePracticeComplete,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSetupView(ThemeData theme, AppLocalizations l10n) {
    final presets = [10, 15, 25, 30, 45, 60];
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    // On a phone in 2077 the length and the key come first, so that nobody has
    // to scroll to begin.
    final short = city != null && ResponsiveUtils.breakpointOf(context).isXs;
    final start = SizedBox(
              width: double.infinity,
              child: N77Token(
                tag: 'act',
                child: FilledButton(
                  // Minimum height only: the button must grow with its
                  // label instead of clipping it at large text scales
                  // (#3459).
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: _starting ? null : _startFocus,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.play_arrow),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l10n.focusForMinutes(_selectedMinutes),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!short) ...[
            Row(
              children: [
                Icon(Icons.timer_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.newFocusSession,
                    softWrap: true,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: AppWeight.emphasis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildSubjectPicker(),
            const SizedBox(height: 16),
            Text(
              l10n.duration,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            ],
            if (archive != null || city != null)
              // The slider and the button say it to assistive technology.
              ExcludeSemantics(
                child: Text(
                  l10n.durationMinutes(_selectedMinutes),
                  style: archive != null
                      ? R99Figure.valueStyle(
                          context,
                          archive,
                        ).apply(fontSizeFactor: 1.8)
                      : AppTheme.kpiStyle(
                          context,
                          color: city!.text,
                        )?.apply(fontSizeFactor: 2.6),
                ),
              ),
            FocusTraversalGroup(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Two even rows on a phone, so that no chip is left over.
                  final width =
                      (archive != null || city != null) &&
                          constraints.maxWidth < 440
                      ? (constraints.maxWidth - 16) / 3
                      : null;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in presets)
                        SizedBox(
                          width: width,
                          child: Semantics(
                            button: true,
                            selected: _selectedMinutes == m,
                            label: l10n.minutesSemantics(m),
                            child: ChoiceChip(
                              label: width == null
                                  ? Text(l10n.durationMinutes(m))
                                  : SizedBox(
                                      width: double.infinity,
                                      child: Text(
                                        l10n.durationMinutes(m),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                              selected: _selectedMinutes == m,
                              onSelected: (v) =>
                                  setState(() => _selectedMinutes = m),
                              visualDensity:
                                  VisualDensity.adaptivePlatformDensity,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            MergeSemantics(
              child: Semantics(
                label: l10n.duration,
                child: Slider(
                  semanticFormatterCallback: (v) => l10n.minutesSemantics(v.round()),
                  value: _selectedMinutes.toDouble(),
                  min: 1,
                  max: 180,
                  divisions: 179,
                  label: l10n.minutesValue(_selectedMinutes),
                  onChanged: (v) => setState(() => _selectedMinutes = v.round()),
                ),
              ),
            ),
            SizedBox(height: short ? 8 : 24),
            if (city == null) start else N77Key(child: start),
            // It need not be chosen, and stands below the key there.
            if (short) ...[const SizedBox(height: 16), _buildSubjectPicker()],
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(ThemeData theme, IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 6),
        Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildPracticeOptionsCard(ThemeData theme, AppLocalizations l10n) {
    final counts = [5, 10, 15, 20, 30, 50];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionLabel(theme, Icons.tune, l10n.sessionType),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: FocusSessionType.values.map((type) {
                final selected = _sessionType == type;
                return Semantics(
                  button: true,
                  selected: selected,
                  child: ChoiceChip(
                    labelStyle: theme.textTheme.labelSmall?.copyWith(
                      color: selected
                          ? theme.colorScheme.onSecondaryContainer
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _iconForSessionType(type),
                          size: 16,
                          color: selected
                              ? theme.colorScheme.onSecondaryContainer
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(child: Text(_labelForSessionType(type, l10n))),
                      ],
                    ),
                    selected: selected,
                    onSelected: (v) => setState(() => _sessionType = type),
                    visualDensity: VisualDensity.adaptivePlatformDensity,
                  ),
                );
              }).toList(),
            ),
            const Divider(height: 24),
            _sectionLabel(theme, Icons.quiz_outlined, l10n.questionsLabel),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: counts.map((n) {
                final selected = _inlinePracticeQuestionCount == n;
                return ChoiceChip(
                  label: Text('$n'),
                  selected: selected,
                  onSelected: (_) => setState(() => _inlinePracticeQuestionCount = n),
                  visualDensity: VisualDensity.adaptivePlatformDensity,
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForSessionType(FocusSessionType type) {
    switch (type) {
      case FocusSessionType.quickPractice:
        return Icons.quickreply;
      case FocusSessionType.spacedRepetition:
        return Icons.replay;
      case FocusSessionType.weakAreaAttack:
        return Icons.psychology;
      case FocusSessionType.freeFocus:
        return Icons.timer;
    }
  }

  String _labelForSessionType(FocusSessionType type, AppLocalizations l10n) {
    switch (type) {
      case FocusSessionType.quickPractice:
        return l10n.quickPractice;
      case FocusSessionType.spacedRepetition:
        return l10n.spacedRepetition;
      case FocusSessionType.weakAreaAttack:
        return l10n.weakAreas;
      case FocusSessionType.freeFocus:
        return l10n.focus;
    }
  }

  Widget _buildSubjectPicker() {
    final l10n = AppLocalizations.of(context)!;
    final subjects = _subjects;
    if (subjects.isEmpty) {
      // At large text scales the button no longer fits beside the hint;
      // let the hint take the full row and the button stand below it.
      final stacked = MediaQuery.textScalerOf(context).scale(13) > 20;
      final hint = Text(
        l10n.addSubjectsForFocusHint,
        style: Theme.of(context).textTheme.bodySmall,
      );
      final addButton = TextButton(
        onPressed: () async {
          await Navigator.pushNamed(context, AppRoutes.subjectSelection);
          if (!mounted) return;
          await _loadSubjects();
          await _loadDueCounts();
        },
        child: Text(l10n.addSubject, textAlign: TextAlign.center),
      );
      final icon = Icon(
        Icons.info_outline,
        color: Theme.of(context).colorScheme.primary,
        size: 20,
      );
      return Semantics(
        label: l10n.addSubjectsForFocusHint,
        child: Card(
          color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          icon,
                          const SizedBox(width: 8),
                          Expanded(child: hint),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: addButton,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      icon,
                      const SizedBox(width: 8),
                      Expanded(child: hint),
                      const SizedBox(width: 4),
                      Flexible(child: addButton),
                    ],
                  ),
          ),
        ),
      );
    }
    final dropdown = safeDropdown<String>(
      items: [
        DropdownMenuItem(
          value: '',
          child: Text(l10n.subjectOptional),
        ),
        ...subjects.map((s) => DropdownMenuItem(
          value: s.id,
          child: Text(s.name),
        )),
      ],
      current: _selectedSubjectId,
      fallback: '',
    );
    return DropdownButtonFormField<String>(
      initialValue: dropdown.value,
      // Large text is cut inside the field and does not run out of it.
      isExpanded: true,
      decoration: InputDecoration(
        labelText: l10n.selectSubjectLabel,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      items: dropdown.items,
      onChanged: (v) => setState(() => _selectedSubjectId = v ?? ''),
    );
  }
}
