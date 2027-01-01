// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/live_voice_dialog.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/errors/handlers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart'
    show LlmSetupException;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show llmAgentProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/core/services/prerequisite_check_service.dart';
import 'package:studyking/features/teaching/providers/teaching_providers.dart'
    show clockProvider, tutorServiceProvider;
import '../../../l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/sessions/presentation/study_cap_enforcement.dart';
import '../services/conversation_manager.dart';
import '../services/conversation_phase.dart';
import '../services/tutor_service.dart';
import '../data/models/lesson_plan_model.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/lesson_progress_bar.dart';
import 'widgets/voice_bar.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/teaching/presentation/widgets/slides_presentation_widget.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/features/teaching/presentation/widgets/lesson_feedback_widget.dart';
import 'package:studyking/features/teaching/presentation/widgets/drawing_canvas_dialog.dart';

class TutorScreen extends ConsumerStatefulWidget {
  final String topicId;
  final String topicTitle;
  final String subjectId;
  final int durationMinutes;
  final TutorService? tutorService;
  final String? scheduledSessionId;

  /// Optional prerequisite checker (tests / callers with a preconfigured
  /// service). Defaults to a plain [PrerequisiteCheckService].
  final PrerequisiteCheckService? prerequisiteCheckService;

  /// Optional pre-roll prompt injected into the conversation after the initial
  /// greeting so the tutor can pick up from a specific student context (e.g.
  /// "I'm stuck on practice question q42 …"). Carried over from the launching
  /// screen so the mentor never has to ask the student to re-describe the
  /// question.
  final String? initialPrompt;

  /// Optional id of the practice question the student was stuck on, carried
  /// from the launching screen via `TutorArgs.contextQuestionId` so the
  /// session can be correlated with that question (#2073).
  final String? contextQuestionId;

  /// Optional id of an already-opened lesson the session should reuse, so
  /// the tutor does not create a duplicate lesson and the recap lands under
  /// the id the lesson detail screen reads (#1853).
  final String? lessonId;

  /// Optional id of an orphaned `inProgress` tutor session to re-adopt
  /// instead of starting a new lesson (from the startup orphan dialog,
  /// #3495).
  final String? resumeSessionId;

  final bool byCall;

  const TutorScreen({
    this.byCall = false,
    super.key,
    required this.topicId,
    required this.topicTitle,
    required this.subjectId,
    this.durationMinutes = Timeouts.defaultLessonDurationMinutes,
    this.tutorService,
    this.scheduledSessionId,
    this.prerequisiteCheckService,
    this.initialPrompt,
    this.contextQuestionId,
    this.lessonId,
    this.resumeSessionId,
  });

  @override
  ConsumerState<TutorScreen> createState() => _TutorScreenState();
}

class _TutorScreenState extends ConsumerState<TutorScreen>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  static final Logger _logger = const Logger('TutorScreen');
  // Not `final`: the Retry button re-runs `_initializeTutor()` after a
  // failed init, so the field must be re-assignable (re-read from the
  // provider or `widget.tutorService`).
  late TutorService _tutorService;
  late final TextEditingController _textController;
  late final ScrollController _scrollController;
  late final FocusNode _inputFocusNode;
  ConversationManager? _manager;

  /// Lesson id captured before [TutorService.endLesson] runs: the service
  /// clears its active lesson in the end-of-lesson reset, but the summary
  /// dialog's feedback widget still needs to link its row to the lesson
  /// (#2446).
  String? _endedLessonId;
  bool _isInitialized = false;
  bool _showSlides = false;

  /// Block ids already answered in the slides deck, so re-entering the deck
  /// cannot record the same block twice (#3775).
  final Set<String> _slideAnsweredBlockIds = {};
  bool _isSending = false;
  bool _initError = false;

  /// Set when the student leaves during startup: a `startLesson` that is
  /// still in flight must cancel the session it persists instead of
  /// orphaning it as `inProgress` (#1449).
  bool _cancelRequested = false;

  /// Set once the lesson has been saved: the ended lesson must stay inert
  /// (no further turns, voice, image or drawing) so nothing after the save
  /// is silently dropped (#1455).
  bool _lessonEnded = false;

  /// True while an end-of-lesson save is in flight, so the End-Lesson action
  /// is disabled and overlapping end requests (dialog, grace timer, back
  /// navigation) do not run the completion UI twice (#643).
  bool _isEnding = false;

  /// The running end-of-lesson run, shared by overlapping callers (#643).
  Future<Result<void>>? _endLessonInFlight;

  /// The in-flight top-level tutor turn, if any. Assigned where a turn is
  /// started and awaited by [_endLessonOnce] after
  /// [ConversationManager.requestStop] so the session snapshot includes the
  /// whole exchange (#1448).
  Future<void>? _activeSend;
  String? _retryMessage;

  /// Message ids already rated via thumbs feedback in this lesson; repeat
  /// taps are ignored so each message stores exactly one feedback row
  /// (#1749).
  final Set<String> _ratedMessageIds = {};

  /// Screen-level message list that mirrors the manager history plus a
  /// streaming tutor placeholder, so replies render progressively while the
  /// LLM stream is still open (the manager only persists the assistant
  /// message after the stream ends).
  String? _initialPrompt;
  List<ConversationMessage> _displayMessages = [];
  Timer? _timer;
  DateTime? _deadline;
  Timer? _closingTimer;
  int _elapsedMinutes = 0;

  /// Clock driving the lesson-minute counter. Injected via `clockProvider` so
  /// tests can move time deterministically (#2464).
  Clock _clock = SystemClock();

  /// Active time already accumulated across suspended segments, plus the
  /// wall-clock start of the segment currently running. Suspended time is
  /// excluded: [didChangeAppLifecycleState] folds the running segment into
  /// [_activeElapsed] on pause and starts a new one on resume, so the lesson
  /// hour counts engaged time only (#2464, canonical active-elapsed
  /// semantics shared with #2451). [_activeSegmentStart] is null while the
  /// app is not in the foreground.
  Duration _activeElapsed = Duration.zero;
  DateTime? _activeSegmentStart;
  LessonPlan? _lessonPlan;
  bool _voiceOutputEnabled = false;
  bool _throttleWasActive = false;

  /// Whether the current lesson's LLM calls failed over to the backup
  /// provider (#1140). Driven out of band by the manager's failover
  /// callback so the notice is a localized banner, never tutor text.
  bool _providerFailoverOccurred = false;

  @override
  bool get wantKeepAlive => true;

  /// The lesson length used by the countdown, progress bar and closing
  /// timer. Non-positive durations (unvalidated route args or a planner
  /// that persisted zero/negative minutes, #2047) are normalised to the
  /// default once, matching [TutorService.startLesson] (#2563).
  int get _plannedDurationMinutes =>
      widget.durationMinutes > 0
          ? widget.durationMinutes
          : Timeouts.defaultLessonDurationMinutes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _textController = TextEditingController();
    _scrollController = ScrollController();
    _inputFocusNode = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initializeTutor();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // One semantics for study time (canonical-suspended-study-time): the
    // lesson clock pauses while the app is not in the foreground, exactly
    // like focus and practice (#2451). The screen-level active clock (#2464)
    // folds/pauses in lockstep so its elapsed minutes exclude suspended
    // time even when the periodic tick itself is suspended.
    if (!_isInitialized) return;
    if (state == AppLifecycleState.resumed) {
      _tutorService.resumeLessonTimer();
      _resumeLessonClock();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _tutorService.pauseLessonTimer();
      _pauseLessonClock();
    }
  }


  Future<void> _initializeTutor() async {
    _tutorService = widget.tutorService ?? ref.read(tutorServiceProvider);
    _clock = ref.read(clockProvider);

    // Resolve the identity once before building the agent or checking
    // prerequisites: the id namespaces every memory key of `llmAgentProvider`
    // and the prerequisite check needs real mastery data, so a failed read
    // must never silently run the tutor identity-less (#2465).
    var studentId = '';
    try {
      studentId = await ref.requireStudentId();
    } catch (e) {
      _logger.w('Failed to read student id', e);
    }
    if (studentId.isEmpty) {
      _logger.w(
        'Student id unavailable; skipping tutor agent and prerequisite check',
      );
      if (mounted) setState(() => _initError = true);
      return;
    }
    final agent = ref.read(llmAgentProvider(studentId));
    _tutorService.llmAgent = agent;

    if (widget.topicId.isNotEmpty) {
      final prereqCheck =
          widget.prerequisiteCheckService ?? PrerequisiteCheckService();
      final prereqResult = await prereqCheck.checkPrerequisites(
        topicId: widget.topicId,
        studentId: studentId,
      );
      if (prereqResult.isSuccess &&
          !prereqResult.data!.isReady &&
          prereqResult.data!.unmetPrerequisiteTopics.isNotEmpty &&
          mounted) {
        // The dialog returns `true` when the student chose to practice the
        // prerequisites first (same polarity as the practice-screen callers),
        // so `true` must leave the tutor and `false` must start the lesson.
        final wantsPrerequisitePractice =
            await PrerequisiteCheckService.showPrerequisiteDialog(
              context,
              unmetTopics: prereqResult.data!.unmetPrerequisiteTopics,
            );
        if (wantsPrerequisitePractice) {
          if (!mounted) return;
          Navigator.pop(context);
          return;
        }
      }
    }

    if (!mounted) return;
    // The Daily Study Cap also covers tutor lessons (#3945): a lesson is
    // real study time, so it must not bypass the overwork guard. Declining
    // leaves the lesson, mirroring the prerequisite decline above.
    // A booked lesson already counts its planned minutes in the cap read,
    // so only an ad-hoc lesson adds its duration on top.
    final booked = widget.scheduledSessionId != null;
    final capAllowsStart = await enforceStudyCapBeforeStart(
      context,
      guard: ref.read(studyCapGuardProvider),
      additionalMinutes: booked ? 0 : _plannedDurationMinutes,
      plannedMinutes: _plannedDurationMinutes,
    );
    if (!capAllowsStart) {
      if (!mounted) return;
      Navigator.pop(context);
      return;
    }
    if (mounted) await _startLesson();
  }

  Future<void> _startLesson() async {
    try {
      final isResume = widget.resumeSessionId != null;
      // Retry after an init/greeting failure: a manager from the failed
      // attempt is still assigned and its TutorSession is still
      // `inProgress` in storage. Cancel it before starting a new lesson so
      // retry does not orphan the first session (#1011). TutorService also
      // cleans up a stale manager in startLesson as a safeguard. A resume
      // retry must not cancel the very session it is re-adopting (#3495).
      // A failed cancel keeps the old state (and the screen) so it can be
      // retried instead of silently orphaning the session (#1583, #2398).
      if (_manager != null && !isResume) {
        final cancelResult = await _tutorService.cancelActiveSession();
        if (!mounted) return;
        if (cancelResult.isFailure) {
          _showCancelSessionFailure(cancelResult, onRetry: _startLesson);
          return;
        }
        _timer?.cancel();
        _cancelClosingGraceTimer();
        if (!mounted) return;
        setState(() {
          _manager = null;
          _isInitialized = false;
          _displayMessages = [];
          _elapsedMinutes = 0;
          _resetLessonClock();
          _lessonPlan = null;
          // Clean retry state: a leftover retry banner or slides view from
          // the failed attempt must not survive into the new lesson (#1748).
          _retryMessage = null;
          _showSlides = false;
          _slideAnsweredBlockIds.clear();
          _ratedMessageIds.clear();
        });
      }
      final l10n = AppLocalizations.of(context)!;
      // The first action on a fresh launch must be attributed to the real
      // student id, never '' (#765). A resume re-adopts an existing session
      // and needs no student id (#3495).
      final startResult = isResume
          ? await _tutorService.resumeLesson(
              sessionId: widget.resumeSessionId!,
              localeName: l10n.localeName,
            )
          : await _tutorService.startLesson(
              studentId: await ref.requireStudentId(),
              subjectId: widget.subjectId,
              topicId: widget.topicId,
              topicTitle: widget.topicTitle,
              durationMinutes: widget.durationMinutes,
              scheduledSessionId: widget.scheduledSessionId,
              openedLessonId: widget.lessonId,
              localeName: l10n.localeName,
            );
      if (startResult.isFailure || startResult.data == null) {
        _logger.w(
            'Failed to initialize tutor conversation', startResult.error);
        if (mounted) {
          setState(() {
            _initError = true;
          });
        }
        return;
      }
      final manager = startResult.data!;

      if (!mounted || _cancelRequested) {
        // The route was left (Cancel/back) while startLesson was still in
        // flight: cancel the session it just persisted instead of leaving it
        // `inProgress`. Scoped to this session id so a newer lesson started
        // in the meantime is never cancelled (#1449). The leaving handler
        // already popped the route, so do not pop again here.
        final startedManager = startResult.data;
        if (startedManager != null) {
          await _tutorService.cancelActiveSession(
            sessionId: startedManager.sessionId,
          );
        }
        return;
      }
      _lessonPlan = manager.lessonPlan;
      final fallbackReason = manager.lessonPlanFallbackReason;
      if (fallbackReason != null && mounted) {
        _logger.w('Lesson plan fell back to default: $fallbackReason');
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(l10n.lessonPlanDefaultNotice)),
        );
      }
      _timer?.cancel();
      _resetLessonClock();
      if (isResume) {
        // Keep the original lesson clock: a resumed session continues the
        // countdown it started with instead of restarting it (#3495).
        _activeElapsed = _clock.now().difference(manager.sessionStartTime);
        _elapsedMinutes = _activeElapsed.inMinutes;
      }

      _deadline = ref
          .read(clockProvider)
          .now()
          .add(Duration(minutes: _plannedDurationMinutes) - _activeElapsed);
      _timer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (!mounted) return;
        // The lesson clock is paused while the app is backgrounded: a tick
        // that still fires (desktop) must not advance the lesson pacing or
        // arm the closing transition (#2451).
        if (_tutorService.isLessonTimerPaused) return;
        // Compute from the active segment instead of incrementing per tick:
        // periodic timers do not replay ticks missed while the isolate was
        // suspended, and suspended time must not consume the class hour
        // (#2464).
        final minutes = _currentActiveElapsed().inMinutes;
        if (minutes == _elapsedMinutes) return;
        setState(() => _elapsedMinutes = minutes);
        final manager = _manager;
        if (_elapsedMinutes >= _plannedDurationMinutes && manager != null) {
          // Enter the closing phase exactly once: stop the per-minute ticks
          // so they cannot re-arm the grace timer after it fired (#2174).
          _timer?.cancel();
          manager.transitionToClosing();
          _startClosingGraceTimer();
        }
      });

      if (mounted) {
        final settings = ref.read(settingsProvider);
        setState(() {
          _manager = manager;
          manager.enableVoiceOutput = _voiceOutputEnabled;
          manager.reduceMotion =
              settings.reduceMotion || MediaQuery.disableAnimationsOf(context);
          // Failover arrives out of band from the LLM service (#1140):
          // show the localized banner instead of any notice text in the
          // tutor's reply bubble.
          manager.onProviderFailover = () {
            if (mounted) setState(() => _providerFailoverOccurred = true);
          };
          _displayMessages = List.of(manager.messages);
          _isInitialized = true;
          _initError = false;
          // Start every lesson with a clean retry/slides state (#1748).
          _retryMessage = null;
          _showSlides = false;
          _slideAnsweredBlockIds.clear();
          _ratedMessageIds.clear();
        });

        // A resumed lesson continues the persisted conversation: a fresh
        // greeting would talk over it and could pose a new exercise while
        // the restored ones are still unrecorded (#3495).
        if (!isResume) {
          if (widget.byCall) {
            unawaited(_openVoice(call: true));
          } else {
            unawaited(_trackSend(_sendInitialGreeting()));
          }
        }
      }
    } catch (e) {
      _logger.w('Failed to initialize tutor conversation', e);
      if (mounted) {
        setState(() {
          _initError = true;
        });
      }
    }
  }

  Future<void> _openVoice({bool call = false}) async {
    final manager = _manager;
    if (manager == null || _isSending) return;
    final turns = await showLiveVoice(
      context,
      ref,
      _displayMessages
          .where((m) => m.isLiveVoiceContext)
          .map((m) => m.liveVoiceTurn),
      clock: ref.read(clockProvider),
      topic: widget.topicTitle,
      call: call,
      goals: _lessonPlan?.goals ?? const [],
      deadline: _deadline,
    );
    if (!mounted || manager != _manager || turns.isEmpty) return;
    setState(() => _isSending = true);
    try {
      final result = await manager.recordCall(turns);
      if (result.isFailure) _logger.w('Could not record call');
    } finally {
      if (mounted) {
        setState(() {
          _displayMessages = List.of(manager.messages);
          _isSending = false;
        });
      }
    }
  }

  /// Cancel pressed on the startup loading screen: mark the in-flight start
  /// so it is cancelled when it resolves, then leave the route (#1449).
  void _cancelStartup() {
    _cancelRequested = true;
    Navigator.of(context).pop();
  }

  Future<void> _sendInitialGreeting() async {
    final manager = _manager;
    if (manager == null) return;

    setState(() => _isSending = true);
    final buffer = StringBuffer();

    final l10n = AppLocalizations.of(context)!;
    final greeting = widget.scheduledSessionId != null
        ? l10n.scheduledLessonGreeting(widget.topicTitle)
        : l10n.readyToLearnAbout(widget.topicTitle);
    // Keep the first explanation at its beginning, even if it streams
    // enough content to fill several screens.
    _initialPrompt = greeting;
    _beginStreamingExchange();
    setState(() {});

    try {
      await for (final chunk in manager.sendMessage(greeting)) {
        if (!mounted) return;
        buffer.write(chunk);
        _updateStreamingMessage(buffer);
        setState(() {});
      }
      _finishStreamingExchange();
    } catch (e) {
      _logger.w('Initial greeting failed: $e');
      _timer?.cancel();
      // A discard during the greeting nulls `_manager`; do not touch the
      // streaming placeholder or show an init error on the exiting screen
      // (#1357).
      if (_manager != null) {
        _finalizeStreamingMessage();
        if (mounted) {
          setState(() {
            _initError = true;
          });
        }
      }
    }

    if (mounted) {
      setState(() {
        _isSending = false;
        _throttleWasActive = _manager?.wasThrottleActive ?? false;
      });
      if (_throttleWasActive) {
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _throttleWasActive = false);
        });
      }
    }

    // If this session was launched with a pre-roll context prompt (e.g. from
    // the practice screen "Ask Tutor" button), deliver it as the first user
    // message so the tutor explains the question instead of asking the student
    // to re-describe it.
    if (mounted &&
        !_isEnding &&
        !_initError &&
        widget.initialPrompt != null &&
        _manager != null) {
      await _sendText(widget.initialPrompt!);
    }
  }

  /// Student interrupts the tutor mid-explanation
  /// (agent_must_read.md §25-30). The manager cancels the in-flight stream,
  /// keeps the partial reply, and the composer re-enables once the turn closes.
  void _stopStreaming() {
    final manager = _manager;
    if (!_isSending || manager == null) return;
    manager.requestStop();
    ref.read(voiceServiceProvider).stopSpeaking();
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _isSending || _manager == null || _lessonEnded) return;
    _textController.clear();
    _retryMessage = null;
    await _trackSend(_sendText(text));
  }

  Future<void> _retryLastMessage() async {
    final text = _retryMessage;
    if (text == null ||
        text.isEmpty ||
        _isSending ||
        _manager == null ||
        _lessonEnded) {
      return;
    }
    _retryMessage = null;
    // The failed turn already persisted this message and graded any exercise
    // answer; the manager keys the retry to that unfinished turn (#2251).
    await _trackSend(_sendText(text, isRetry: true));
  }

  /// Keeps [_activeSend] pointed at the running turn so ending the lesson can
  /// stop and await it instead of snapshotting a half-finished exchange
  /// (#1448).
  Future<void> _trackSend(Future<void> turn) async {
    _activeSend = turn;
    try {
      await turn;
    } finally {
      if (identical(_activeSend, turn)) _activeSend = null;
    }
  }

  /// Sends [text] through the tutor.
  ///
  /// [isRetry] is display-only: a retried message is already in the manager
  /// history, so it must not be rendered twice. The manager keys the retry
  /// idempotence to the unfinished turn itself (#2251).
  Future<void> _sendText(String text, {bool isRetry = false}) async {
    final manager = _manager;
    if (manager == null) return;
    setState(() => _isSending = true);
    final buffer = StringBuffer();
    _beginStreamingExchange(studentContent: isRetry ? null : text);
    setState(() {});
    _scrollToBottom();
    try {
      await for (final chunk in manager.sendMessage(text)) {
        if (!mounted) return;
        buffer.write(chunk);
        _updateStreamingMessage(buffer);
        setState(() {});
        _scrollToBottom();
      }
      _finishStreamingExchange();
    } catch (e) {
      _logger.w('Stream failed', e);
      // The route can be popped while the stream is failing (back →
      // confirm exit in _handleBackNavigation); stop before touching
      // the context or the UI.
      if (!mounted) return;
      // ignore: use_build_context_synchronously
      final l10n = AppLocalizations.of(context)!;
      if (e is LlmSetupException) {
        // Setup failures are not answers (#1824): show the localized setup
        // prompt as transient UI feedback, never persist it into
        // conversation memory and never speak it. The manager persisted the
        // student message; the empty streaming placeholder is dropped by
        // rebuilding from its history.
        _finishStreamingExchange();
        setState(() {});
        AppErrorHandler.showError(context, e.localizedMessage(l10n));
        _scrollToBottom();
      } else {
        final errorStr = e.toString();
        final providerName = manager.providerName;
        String userMessage;
        if (errorStr.contains('timed out')) {
          userMessage = l10n.providerTimedOut(providerName);
        } else if (errorStr.contains('Connection refused') ||
            errorStr.contains('SocketException')) {
          userMessage = l10n.providerConnectionFailed(providerName);
        } else {
          userMessage = l10n.responseInterrupted;
        }
        await manager.addAssistantMessage(userMessage);
        if (!mounted) return;
        _finishStreamingExchange();
        _retryMessage = text;
        setState(() {});
        _scrollToBottom();
      }
    }

    if (mounted) {
      setState(() {
        _isSending = false;
        _throttleWasActive = _manager?.wasThrottleActive ?? false;
      });
      if (_throttleWasActive) {
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _throttleWasActive = false);
        });
      }
    }
    await _checkpointProgress();
    if (!mounted) return;
    _scrollToBottom();
    _inputFocusNode.requestFocus();
  }

  /// Persists the lesson's evaluated exercises on its session row so a
  /// process death cannot lose the mastery/attempt write-through (#3495).
  /// Never runs after the lesson ended, so it cannot resurrect a completed
  /// session as an orphan.
  Future<void> _checkpointProgress() async {
    if (_lessonEnded || _manager == null) return;
    final result = await _tutorService.checkpointSession();
    if (result.isFailure) {
      _logger.w('Failed to checkpoint lesson progress: ${result.error}');
    }
  }

  void _cancelRetryMessage() {
    setState(() {
      _retryMessage = null;
    });
  }

  ConversationMessage _studentMessage(
    ConversationManager manager,
    String content,
  ) => ConversationMessage(
    id: 'student_${DateTime.now().microsecondsSinceEpoch}',
    sessionId: manager.sessionId,
    role: MessageRole.student,
    type: MessageType.text,
    content: content,
    timestamp: DateTime.now(),
  );

  ConversationMessage _streamingPlaceholder(ConversationManager manager) =>
      ConversationMessage(
        id: 'tutor_${DateTime.now().microsecondsSinceEpoch}',
        sessionId: manager.sessionId,
        role: MessageRole.tutor,
        type: MessageType.text,
        content: '',
        timestamp: DateTime.now(),
        isStreaming: true,
      );

  /// Mirrors the manager history and appends a streaming tutor placeholder so
  /// a typing indicator is visible before the first chunk arrives.
  void _beginStreamingExchange({String? studentContent}) {
    final manager = _manager;
    if (manager == null) return;
    _displayMessages = [
      ...manager.messages,
      if (studentContent != null) _studentMessage(manager, studentContent),
      _streamingPlaceholder(manager),
    ];
  }

  /// Rebuilds from the manager history (which gains the student message and
  /// any evaluation system message before the first chunk) and updates the
  /// placeholder with the accumulated stream content.
  void _updateStreamingMessage(StringBuffer buffer) {
    final manager = _manager;
    // A discard mid-stream nulls the manager while the loop may still
    // deliver a chunk (#1357).
    if (manager == null || _displayMessages.isEmpty) return;
    _displayMessages = [
      ...manager.messages,
      _displayMessages.last.copyWith(
        content: buffer.toString(),
        isStreaming: true,
      ),
    ];
  }

  /// The manager persisted the assistant message; replace the placeholder
  /// with the real history.
  void _finishStreamingExchange() {
    final manager = _manager;
    if (manager == null) return;
    _displayMessages = List.of(manager.messages);
  }

  /// Stream failed without an assistant message being added: stop the typing
  /// indicator but keep any partial text that already arrived.
  void _finalizeStreamingMessage() {
    if (_displayMessages.isEmpty) return;
    _displayMessages = [
      ..._displayMessages.sublist(0, _displayMessages.length - 1),
      _displayMessages.last.copyWith(isStreaming: false),
    ];
  }

  Future<void> _pickImage() async {
    final manager = _manager;
    if (manager == null || _isSending || _lessonEnded) return;

    final l10n = AppLocalizations.of(context)!;
    final source = await showDialog<ImageSource>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.captureImage),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
            child: MenuActionLabel(Icons.camera_alt, l10n.camera),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
            child: MenuActionLabel(Icons.photo_library, l10n.gallery),
          ),
        ],
      ),
    );

    if (source == null || !mounted) return;

    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: source,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 80,
    );

    if (pickedFile == null || !mounted) return;

    setState(() => _isSending = true);

    Uint8List bytes;
    try {
      bytes = await pickedFile.readAsBytes();
    } catch (e) {
      // The picked temp file can already be cleaned up or unreadable; without
      // this the composer would stay in the sending state with no error
      // shown and no way back (#1454).
      _logger.w('Failed to read picked image', e);
      if (mounted) setState(() => _isSending = false);
      return;
    }
    // The byte read is file I/O and can outlive a route pop
    // (back → confirm exit); guard the post-await UI mutation
    // like the other async paths do.
    if (!mounted) return;

    final base64Image = base64Encode(bytes);

    _beginStreamingExchange();
    setState(() {});
    _scrollToBottom();

    final buffer = StringBuffer();
    try {
      await for (final chunk in manager.processImage(base64Image)) {
        if (!mounted) return;
        buffer.write(chunk);
        _updateStreamingMessage(buffer);
        setState(() {});
        _scrollToBottom();
      }
      _finishStreamingExchange();
    } catch (e) {
      _logger.w('Image processing failed', e);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        await manager.addAssistantMessage(l10n.errorWithResponse);
        // The persist above can outlive the route (back → confirm
        // exit); do not touch the UI once the State is disposed.
        if (!mounted) return;
        _finishStreamingExchange();
        setState(() {});
      }
    }

    if (mounted) setState(() => _isSending = false);
    await _checkpointProgress();
    _scrollToBottom();
  }

  Future<void> _openDrawingCanvas() async {
    final manager = _manager;
    if (manager == null || _isSending || _lessonEnded) return;

    final l10n = AppLocalizations.of(context)!;
    final result = await showDialog<CanvasSubmitResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => DrawingCanvasDialog(
        l10n: l10n,
        largeTouchTargets: ref.watch(settingsProvider).largeTouchTargets,
      ),
    );

    if (result == null || !mounted) return;

    setState(() => _isSending = true);

    final isTextSubmission = result.isText && result.text != null;
    _beginStreamingExchange(
      studentContent: isTextSubmission ? result.text : null,
    );
    setState(() {});
    _scrollToBottom();

    final buffer = StringBuffer();
    try {
      if (isTextSubmission) {
        await for (final chunk in manager.sendMessage(result.text!)) {
          if (!mounted) return;
          buffer.write(chunk);
          _updateStreamingMessage(buffer);
          setState(() {});
          _scrollToBottom();
        }
      } else if (result.imageData != null) {
        final base64Drawing = base64Encode(result.imageData!);
        await for (final chunk in manager.processImage(
          base64Drawing,
          mediaType: 'image/png',
        )) {
          if (!mounted) return;
          buffer.write(chunk);
          _updateStreamingMessage(buffer);
          setState(() {});
          _scrollToBottom();
        }
      }
      _finishStreamingExchange();
    } catch (e) {
      _logger.w('Drawing processing failed', e);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        await manager.addAssistantMessage(l10n.errorWithResponse);
        // The persist above can outlive the route (back → confirm
        // exit); do not touch the UI once the State is disposed.
        if (!mounted) return;
        _finishStreamingExchange();
        setState(() {});
      }
    }

    if (mounted) setState(() => _isSending = false);
    await _checkpointProgress();
    _scrollToBottom();
  }

  void _onTranscriptionSubmitted(String text) {
    _textController.text = text;
    _sendMessage();
  }

  void _clearConversation() {
    final manager = _manager;
    // Clearing mid-stream would empty the list the stream handler is
    // updating through `_displayMessages.last` (#1204); wait for the turn
    // to finish instead.
    if (manager == null || _isSending) return;
    final l10n = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.clearConversation),
        content: Text(l10n.clearConversation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              // Clear the persisted transcript too, not just memory: a
              // "cleared" conversation must not come back from Hive (#2190).
              final clearResult = await manager.clearMessages();
              if (!mounted) return;
              if (clearResult.isFailure) {
                _logger.w(
                  'Failed to clear the conversation: ${clearResult.error}',
                );
                showAppSnackBar(
                  context,
                  l10n.failedToDeleteSession(clearResult.error ?? ''),
                  kind: AppSnackBarKind.error,
                );
                return;
              }
              setState(() {
                _displayMessages = List.of(manager.messages);
              });
            },
            child: Text(l10n.clearConversation),
          ),
        ],
      ),
    );
  }

  void _showEndLessonConfirmation() {
    if (_manager == null || _lessonEnded || _isEnding) return;
    final l10n = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.endLesson),
        content: Text(l10n.endLessonConfirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.continueLesson),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _endLesson();
            },
            child: Text(l10n.endLesson),
          ),
        ],
      ),
    );
  }

  Future<void> _handleBackNavigation() async {
    if (_lessonEnded) {
      // The lesson is already saved; back just leaves the ended screen.
      Navigator.of(context).pop();
      return;
    }
    if (_isEnding) {
      // An end-of-lesson save is in flight and owns the outcome UI; starting
      // a competing save/discard here would double-write or drop it (#643).
      return;
    }
    if (_manager == null) {
      // A start may still be in flight (Cancel/back during startup); mark it
      // so _startLesson cancels the session it persists instead of
      // orphaning it as `inProgress` (#1449).
      _cancelRequested = true;
      if (_initError) {
        await _cancelAfterInitErrorAndExit();
        return;
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.endLesson),
        content: Text(l10n.backNavigationConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: Text(l10n.continueLesson),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: Text(l10n.discardAndExit),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: Text(l10n.saveAndExit),
          ),
        ],
      ),
    );
    if (result == 'cancel' || result == null) return;
    if (result == 'discard') {
      await _discardAndExit();
      return;
    }
    if (result == 'save') {
      // Only pop once the lesson actually persisted; on failure stay on
      // the screen with a retryable error instead of claiming "saved".
      await _tryEndLesson(() {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  /// Discards the active lesson and leaves the screen, but only once the
  /// cancelled status actually persisted. A failed cancel keeps the screen
  /// (and the tutor state) so the student can retry instead of leaving an
  /// orphaned `inProgress` session behind (#1583, #2398).
  Future<void> _discardAndExit() async {
    _cancelClosingGraceTimer();
    // Stop the in-flight turn before dropping the manager: the stream loop
    // outlives this method and would otherwise dereference the nulled
    // manager on its next chunk (#1357).
    _manager?.requestStop();
    final cancelResult = await _tutorService.cancelActiveSession();
    if (!mounted) return;
    if (cancelResult.isFailure) {
      _showCancelSessionFailure(cancelResult, onRetry: _discardAndExit);
      return;
    }
    _manager = null;
    Navigator.of(context).pop();
  }

  /// Leaves the error state after a failed init, cancelling the in-progress
  /// session first. A failed cancel keeps the screen so it can be retried
  /// (#1583, #2398).
  Future<void> _cancelAfterInitErrorAndExit() async {
    final cancelResult = await _tutorService.cancelActiveSession();
    if (!mounted) return;
    if (cancelResult.isFailure) {
      _showCancelSessionFailure(
        cancelResult,
        onRetry: _cancelAfterInitErrorAndExit,
      );
      return;
    }
    Navigator.of(context).pop();
  }

  /// Surfaces a failed [TutorService.cancelActiveSession] with a retry
  /// action. The service keeps the tutor state on failure, so retrying the
  /// same operation is safe and the only way to avoid an orphaned session.
  void _showCancelSessionFailure(
    Result<void> result, {
    required Future<void> Function() onRetry,
  }) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    _logger.w('Failed to cancel the active tutor session: ${result.error}');
    showAppSnackBar(
      context,
      l10n.failedToSaveSession(result.error ?? ''),
      kind: AppSnackBarKind.error,
      action: SnackBarAction(
        label: l10n.retry,
        onPressed: () => unawaited(onRetry()),
      ),
    );
  }

  Future<void> _endLesson() async {
    await _tryEndLesson(() {
      if (mounted) _showSummaryDialog();
    });
  }

  /// Ends the lesson and runs [onEnded] only when the final save succeeded.
  /// A failed save is surfaced with a retry action and the "saved" summary
  /// (or the exit pop) is withheld (#1008).
  ///
  /// While an end is in flight a second request is ignored: the in-flight
  /// caller owns the outcome UI, so the summary dialog (or exit pop) cannot be
  /// shown twice (#643).
  Future<void> _tryEndLesson(FutureOr<void> Function() onEnded) async {
    if (_isEnding) return;
    _isEnding = true;
    if (mounted) setState(() {});
    try {
      final result = await _endLessonInternal();
      if (!mounted) return;
      if (result.isFailure) {
        _showEndLessonSaveFailure(
          result,
          onRetry: () => _tryEndLesson(onEnded),
        );
        return;
      }
      // The lesson is saved: from here on nothing may start another turn, so
      // the ended screen cannot talk to a completed manager (#1455).
      setState(() => _lessonEnded = true);
      await onEnded();
    } finally {
      _isEnding = false;
      if (mounted) setState(() {});
    }
  }

  void _showEndLessonSaveFailure(
    Result<void> result, {
    required Future<void> Function() onRetry,
  }) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    _logger.w('Failed to save ended lesson: ${result.error}');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.failedToSaveSession(result.error ?? '')),
        action: SnackBarAction(
          label: l10n.retry,
          onPressed: () => unawaited(onRetry()),
        ),
      ),
    );
  }

  Future<Result<void>> _endLessonInternal() {
    final inFlight = _endLessonInFlight;
    if (inFlight != null) return inFlight;
    final future = _endLessonOnce().whenComplete(() {
      _endLessonInFlight = null;
    });
    _endLessonInFlight = future;
    return future;
  }

  Future<Result<void>> _endLessonOnce() async {
    final manager = _manager;
    if (manager == null) return Result.success(null);
    _cancelClosingGraceTimer();
    // A reply still streaming must not grade or speak after the save (#3474):
    // stop it and let the turn close before TutorService snapshots the
    // session, so the last exchange is not missing from the saved session,
    // mastery attempts, summary and recap (#1448).
    if (_isSending) {
      manager.requestStop();
      await _activeSend;
    }
    // Capture the lesson id before ending: endLesson resets the service's
    // active lesson, and the summary dialog's feedback must still be linked
    // to the lesson that just ended (#2446).
    _endedLessonId = _tutorService.currentLessonId;
    // TutorService.endLesson already generates and stores the session
    // summary and lesson recap; generating another summary here would be a
    // duplicate LLM call whose text no caller displays. Its Result is
    // honoured: only a successful save counts as "saved" (#1008).
    final result = await _tutorService.endLesson();
    if (result.isFailure) {
      // Keep `_timer`/`_manager` alive so the student can retry the save
      // from the error snackbar instead of losing the lesson.
      return result;
    }
    _timer?.cancel();
    return result;
  }

  /// Starts a fresh active segment for a new lesson and clears the counter.
  void _resetLessonClock() {
    _activeElapsed = Duration.zero;
    _activeSegmentStart = _clock.now();
  }

  /// Active lesson time right now: folded segments plus the running one.
  Duration _currentActiveElapsed() {
    final start = _activeSegmentStart;
    if (start == null) return _activeElapsed;
    return _activeElapsed + _clock.now().difference(start);
  }

  /// Stops counting while the app is suspended or backgrounded.
  void _pauseLessonClock() {
    final start = _activeSegmentStart;
    if (start == null) return;
    _activeElapsed += _clock.now().difference(start);
    _activeSegmentStart = null;
  }

  /// Resumes counting when the app returns to the foreground.
  void _resumeLessonClock() {
    _activeSegmentStart ??= _clock.now();
  }

  void _startClosingGraceTimer() {
    // Idempotent: the periodic timer calls this every minute once the
    // duration has elapsed, so re-arming here would cancel the pending
    // grace timer each tick and it could never fire.
    if (_closingTimer != null) return;
    _closingTimer = Timer(const Duration(minutes: 3), () {
      _closingTimer = null;
      if (!mounted || _manager == null) return;
      _logger.i('Closing grace period expired, auto-ending lesson');
      unawaited(
        _tryEndLesson(() {
          if (mounted) _showSummaryDialog();
        }),
      );
    });
  }

  void _cancelClosingGraceTimer() {
    _closingTimer?.cancel();
    _closingTimer = null;
  }

  Future<void> _navigateToFocusPractice() async {
    if (!mounted) return;
    Navigator.of(context).pop();
    await Navigator.pushNamed(
      context,
      AppRoutes.focusMode,
      arguments: FocusTimerScreenArgs(
        preselectedSubjectId: widget.subjectId,
        preselectedTopicId: widget.topicId,
        preselectedTopicTitle: widget.topicTitle,
      ),
    );
  }

  Future<void> _navigateToLessonBlocksPractice() async {
    if (!mounted) return;
    Navigator.of(context).pop();
    await Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(
        subjectId: widget.subjectId,
        topicId: widget.topicId,
        isSpacedRepetition: true,
      ),
    );
  }

  void _showSummaryDialog() {
    final l10n = AppLocalizations.of(context)!;
    final manager = _manager;
    if (manager == null) return;

    showDialog(
      context: context,
      // Done (or back navigation) is the only way out: dismissing the
      // summary with a barrier tap used to leave the ended lesson
      // interactive, silently dropping later turns (#1455).
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.lessonComplete),
        content: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.lessonSavedMessage),
              const SizedBox(height: 16),
              _buildSummaryStats(ctx, manager),
              const SizedBox(height: 16),
              const Divider(),
              Text(
                l10n.practiceAgain,
                style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                  fontWeight: AppWeight.emphasis,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _navigateToFocusPractice();
                  },
                  icon: const Icon(Icons.school, size: AppIconSize.inline),
                  label: Text(l10n.practiceTheseTopics),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _navigateToLessonBlocksPractice();
                  },
                  icon: const Icon(Icons.refresh, size: AppIconSize.inline),
                  label: Text(l10n.practiceLessonBlocks),
                ),
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              LessonFeedbackWidget(
                studentId: manager.studentId,
                targetType: 'lesson',
                lessonId: _endedLessonId,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final navigator = Navigator.of(context);
              Navigator.of(ctx).pop();
              Future.microtask(() => navigator.pop());
            },
            child: Text(l10n.done),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryStats(BuildContext context, ConversationManager manager) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.sessionDurationMinutes(_elapsedMinutes),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        // Wrap, not Row: at 2.0x text scale (and in es) the chips' intrinsic
        // widths exceed the dialog, and Wrap moves the ones that no longer
        // fit to a new run instead of painting an overflow (#3342). Each
        // chip fits on its own run because a Wrap gives a child the full
        // available width.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _statChip(
              context,
              Icons.quiz_outlined,
              l10n.questionsCountLabel(manager.exerciseCount),
            ),
            _statChip(
              context,
              Icons.check_circle,
              l10n.correctCount(manager.correctCount),
              color: Theme.of(context).colorScheme.primary,
            ),
            _statChip(
              context,
              Icons.speed,
              l10n.paceLabel((manager.adaptivePace * 100).round()),
            ),
          ],
        ),
      ],
    );
  }

  Widget _statChip(
    BuildContext context,
    IconData icon,
    String label, {
    Color? color,
  }) {
    final cs = Theme.of(context).colorScheme;
    return StatusBadge(
      icon: icon,
      label: label,
      foreground: cs.onSurface,
      background: (color ?? cs.primary).withValues(alpha: 0.12),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        final reduceMotion =
            ref.read(settingsProvider).reduceMotion ||
            MediaQuery.disableAnimationsOf(context);
        if (reduceMotion) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        } else {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: Timeouts.ms100,
            curve: Curves.easeOut,
          );
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _textController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    _timer?.cancel();
    _closingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    final remaining = _plannedDurationMinutes - _elapsedMinutes;
    final isEnding = remaining <= 0;
    final voiceController = ref.watch(voiceServiceProvider);

    return PopScope(
      // Always route back through the screen: during startup this lets
      // _handleBackNavigation cancel an in-flight startLesson instead of
      // popping the route and orphaning the persisted session (#1449).
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackNavigation();
      },
      child: Scaffold(
        appBar: ScreenAppBar(
          toolbarHeight: ScreenAppBar.heightFor(context),
          maxWidth: ResponsiveUtils.formMaxWidth,
          title: N77Head(widget.topicTitle),
          commands: [
            if (_isInitialized && _manager != null) ...[
              if (_lessonBlocks.isNotEmpty)
                AppBarAction(
                  _showSlides ? Icons.chat_bubble_outline : Icons.slideshow,
                  _showSlides ? l10n.chat : l10n.slides,
                  () => setState(() {
                    _showSlides = !_showSlides;
                    if (_showSlides) _manager?.markSlidesUsed();
                  }),
                  primary: true,
                ),
              AppBarAction(
                Icons.call_outlined,
                l10n.lessonByCall,
                _isSending || isEnding ? null : () => _openVoice(call: true),
                primary: true,
              ),
              AppBarAction(
                Icons.graphic_eq,
                l10n.liveVoice,
                _isSending || isEnding ? null : _openVoice,
              ),
              AppBarAction(
                _voiceOutputEnabled ? Icons.volume_up : Icons.volume_off,
                _voiceOutputEnabled ? l10n.speakerDisable : l10n.speakerEnable,
                () => setState(() {
                  _voiceOutputEnabled = !_voiceOutputEnabled;
                  _manager?.enableVoiceOutput = _voiceOutputEnabled;
                }),
                primary: true,
              ),
              AppBarAction(
                Icons.stop_circle_outlined,
                l10n.endLesson,
                _lessonEnded || _isEnding ? null : _showEndLessonConfirmation,
              ),
              AppBarAction(
                Icons.refresh,
                l10n.clearConversation,
                _isSending ? null : _clearConversation,
              ),
            ],
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveUtils.paddedFormWidth(context),
            ),
            child: Column(
              children: [
                if (_isInitialized && _manager != null)
                  Column(
                    children: [
                      LessonProgressBar(
                        elapsedMinutes: _elapsedMinutes,
                        plannedDurationMinutes: _plannedDurationMinutes,
                        exerciseCount: _manager?.exerciseCount ?? 0,
                        correctCount: _manager?.correctCount ?? 0,
                        topicTitle: widget.topicTitle,
                        showTopic: false,
                        lessonPlan: _lessonPlan,
                      ),
                      _buildPhaseIndicator(),
                    ],
                  ),
                if (_initError)
                  Expanded(child: _buildInitErrorCard(l10n))
                else
                  Expanded(
                    child: _isInitialized && _manager != null
                        ? (_showSlides &&
                                  _tutorService.currentLessonBlocks != null &&
                                  _tutorService.currentLessonBlocks!.isNotEmpty
                              ? _buildSlidesView()
                              : _buildMessageList(
                                  l10n,
                                  isEnding,
                                  ref.watch(settingsProvider).reduceMotion ||
                                      MediaQuery.disableAnimationsOf(context),
                                ))
                        : TutorLoading(onCancel: _cancelStartup),
                  ),
                if (isEnding && _isInitialized && _manager != null)
                  _buildTimeEndedBanner(l10n),
                if (_retryMessage != null) _buildRetryBanner(l10n),
                if (_providerFailoverOccurred)
                  _buildProviderFailoverBanner(l10n),
                if (_throttleWasActive)
                  Semantics(
                    liveRegion: true,
                    excludeSemantics: true,
                    label: l10n.pleaseWait,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 12,
                            height: 12,
                            child: LoadingIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            l10n.pleaseWait,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!_showSlides)
                  ConversationInput(
                    controller: _textController,
                    focusNode: _inputFocusNode,
                    isEnabled: _isInitialized && !_lessonEnded,
                    isLoading: _isSending,
                    hintText: ResponsiveUtils.breakpointOf(context).isXs
                        ? l10n.tutorComposerHintShort
                        : l10n.typeYourMessage,
                    sendTooltip: l10n.send,
                    onSend: _sendMessage,
                    onStop: _isSending ? _stopStreaming : null,
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: VoiceBar(
                            controller: voiceController,
                            onTranscriptionSubmitted: _onTranscriptionSubmitted,
                            isEnabled: _isInitialized && !_isSending && !_lessonEnded,
                            reduceMotion:
                                ref.watch(settingsProvider).reduceMotion ||
                                MediaQuery.disableAnimationsOf(context),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.image_outlined),
                          onPressed: _isInitialized && !_isSending && !_lessonEnded
                              ? () => _trackSend(_pickImage())
                              : null,
                          tooltip: l10n.captureImage,
                        ),
                        IconButton(
                          icon: const Icon(Icons.draw_outlined),
                          onPressed: _isInitialized && !_isSending && !_lessonEnded
                              ? () => _trackSend(_openDrawingCanvas())
                              : null,
                          tooltip: l10n.openDrawingCanvas,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhaseIndicator() {
    final manager = _manager;
    if (manager == null) return const SizedBox.shrink();
    final phase = manager.phase;
    final theme = Theme.of(context);
    IconData icon;
    Color color;
    switch (phase) {
      case ConversationPhase.greeting:
        icon = Icons.waving_hand_outlined;
        color = theme.colorScheme.tertiary;
        break;
      case ConversationPhase.teaching:
        icon = Icons.school_outlined;
        color = theme.colorScheme.primary;
        break;
      case ConversationPhase.exercise:
        icon = Icons.quiz_outlined;
        color = theme.colorScheme.secondary;
        break;
      case ConversationPhase.feedback:
        icon = Icons.feedback_outlined;
        color = theme.colorScheme.tertiary;
        break;
      case ConversationPhase.adaptiveReview:
        icon = Icons.psychology_outlined;
        color = theme.colorScheme.secondary;
        break;
      case ConversationPhase.closing:
        icon = Icons.summarize_outlined;
        color = theme.colorScheme.onSurfaceVariant;
        break;
    }
    final l10n = AppLocalizations.of(context)!;
    final phaseLabel = switch (phase) {
      ConversationPhase.greeting => l10n.phaseGreeting,
      ConversationPhase.teaching => l10n.phaseTeaching,
      ConversationPhase.exercise => l10n.phaseExercise,
      ConversationPhase.feedback => l10n.phaseFeedback,
      ConversationPhase.adaptiveReview => l10n.phaseAdaptiveReview,
      ConversationPhase.closing => l10n.phaseClosing,
    };
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: ResponsiveUtils.screenPadding(context).horizontal / 2,
        vertical: 2,
      ),
      child: Row(
        children: [
          Icon(icon, size: AppIconSize.small, color: color),
          const SizedBox(width: 4),
          Semantics(
            header: true,
            child: Text(
              phaseLabel,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInitErrorCard(AppLocalizations l10n) {
    return ErrorRetryWidget(
      title: l10n.tutorLoadFailed,
      message: l10n.checkApiSettingsHint,
      secondaryAction: OutlinedButton.icon(
        onPressed: () => Navigator.pushNamed(context, AppRoutes.apiConfig),
        icon: const Icon(Icons.settings),
        label: Text(l10n.goToSettings),
      ),
      onRetry: () {
        setState(() => _initError = false);
        _initializeTutor();
      },
    );
  }

  Widget _buildTimeEndedBanner(AppLocalizations l10n) {
    // Inserted by the clock, not by a tap, so it is announced (#4130).
    return Semantics(
      container: true,
      liveRegion: true,
      excludeSemantics: true,
      label: l10n.lessonTimeEnded,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: Theme.of(context).colorScheme.errorContainer,
        child: Row(
          children: [
            Icon(
              Icons.access_alarm,
              size: AppIconSize.inline,
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.lessonTimeEnded,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontWeight: AppWeight.title,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRetryBanner(AppLocalizations l10n) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: cs.errorContainer,
      child: Row(
        children: [
          Icon(
            Icons.error_outline,
            size: AppIconSize.inline,
            color: cs.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                l10n.messageFailedRetry,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onErrorContainer),
              ),
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: cs.onErrorContainer),
            onPressed: _retryLastMessage,
            icon: const Icon(Icons.refresh, size: AppIconSize.inline),
            label: Text(l10n.retry),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: cs.onErrorContainer),
            onPressed: _cancelRetryMessage,
            icon: const Icon(Icons.close, size: AppIconSize.inline),
            label: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }

  /// Localized out-of-band failover banner (#1140): rendered in the
  /// presentation layer so the English control text never becomes part of
  /// the tutor's persisted reply.
  Widget _buildProviderFailoverBanner(AppLocalizations l10n) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      label: l10n.providerFailoverNotice,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: cs.tertiaryContainer,
        child: Row(
          children: [
            Icon(
              Icons.swap_horiz,
              size: AppIconSize.inline,
              color: cs.onTertiaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.providerFailoverNotice,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onTertiaryContainer),
              ),
            ),
            IconButton(
              onPressed: () =>
                  setState(() => _providerFailoverOccurred = false),
              icon: const Icon(Icons.close, size: AppIconSize.inline),
              color: cs.onTertiaryContainer,
              tooltip: l10n.cancel,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitMessageFeedback(
    ConversationMessage message,
    FeedbackSentiment sentiment,
  ) async {
    final manager = _manager;
    if (manager == null || message.id.isEmpty) return;
    // One rating per message: ignore repeat taps (including a rapid
    // double-tap while the first submit is still in flight, since the id
    // is recorded synchronously before the await) (#1749).
    if (_ratedMessageIds.contains(message.id)) return;
    _ratedMessageIds.add(message.id);
    final l10n = AppLocalizations.of(context);
    try {
      final repo = ref.read(lessonFeedbackRepositoryProvider);
      final result = await repo.submitFeedback(
        studentId: manager.studentId,
        targetType: 'explanation',
        messageId: message.id,
        sentiment: sentiment.name,
      );
      if (result.isFailure) {
        // Not rated after all: allow the student to try again.
        _ratedMessageIds.remove(message.id);
        if (mounted && l10n != null) {
          _logger.w('Failed to submit message feedback: ${result.error}');
        }
      } else if (mounted) {
        // Rebuild so the thumbs callbacks for this message null out.
        setState(() {});
        if (l10n != null) {
          showAppSnackBar(
            context,
            l10n.feedbackThanks,
            kind: AppSnackBarKind.success,
            duration: const Duration(seconds: 2),
          );
        }
      }
    } catch (e) {
      _ratedMessageIds.remove(message.id);
      _logger.w('Unexpected error submitting message feedback', e);
    }
  }

  Widget _buildMessageList(
    AppLocalizations l10n,
    bool isEnding,
    bool reduceMotion,
  ) {
    final first = _displayMessages.firstOrNull;
    final messages =
        first?.role == MessageRole.student && first?.content == _initialPrompt
        ? _displayMessages.sublist(1)
        : _displayMessages;
    if (messages.isEmpty) {
      return TutorEmptyConversation(onAsk: _inputFocusNode.requestFocus);
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ListView.builder(
        controller: _scrollController,
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: messages.length,
        itemBuilder: (context, index) {
          final msg = messages[index];
          final isTutor = msg.role == MessageRole.tutor;
          final child = ChatBubble(
            message: msg,
            showSender: index == 0 || messages[index - 1].role != msg.role,
            reduceMotion: reduceMotion,
            onSpeak:
                isTutor &&
                    _voiceOutputEnabled &&
                    !msg.isStreaming &&
                    msg.content.isNotEmpty
                ? () => ref
                      .read(voiceServiceProvider)
                      .speak(msg.content, localeName: l10n.localeName)
                : null,
            onThumbsUp:
                isTutor &&
                    !msg.isStreaming &&
                    !_ratedMessageIds.contains(msg.id)
                ? () => _submitMessageFeedback(msg, FeedbackSentiment.positive)
                : null,
            onThumbsDown:
                isTutor &&
                    !msg.isStreaming &&
                    !_ratedMessageIds.contains(msg.id)
                ? () => _submitMessageFeedback(msg, FeedbackSentiment.negative)
                : null,
          );
          if (reduceMotion) return child;
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 300),
            builder: (context, value, child) =>
                Opacity(opacity: value, child: child),
            child: child,
          );
        },
      ),
    );
  }

  List<LessonBlock> get _lessonBlocks =>
      _tutorService.currentLessonBlocks ?? [];

  /// Persists an answer submitted from the slides deck. The deck renders the
  /// same lesson blocks as the chat, so an answer there is a real in-lesson
  /// exercise: the manager keeps it for the lesson-end mastery/SM-2
  /// write-through instead of discarding it (#3775). Block ids are deduped so
  /// re-entering the deck cannot record one block twice.
  void _onSlideAnswered(LessonBlock block, bool? isCorrect, String answer) {
    if (!_slideAnsweredBlockIds.add(block.id)) return;
    unawaited(
      _manager?.recordSlideAnswer(
        questionText: block.content,
        studentAnswer: answer,
        isCorrect: isCorrect,
      ),
    );
  }

  Widget _buildSlidesView() {
    final blocks = _lessonBlocks;
    return SlidesPresentationWidget(
      blocks: blocks,
      onClose: () => setState(() => _showSlides = false),
      onAnswered: _onSlideAnswered,
    );
  }
}

class TutorEmptyConversation extends StatelessWidget {
  const TutorEmptyConversation({super.key, required this.onAsk});

  final VoidCallback onAsk;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return EmptyStateWidget(
      icon: Icons.chat_bubble_outline,
      title: l10n.tutorEmptyTitle,
      subtitle: l10n.tutorEmptyHint,
      // The field to type in is in sight, so a second way to it is left to
      // the 1999 and 2077 pages (#4270).
      actionLabel: hasRoomBehind(context) ? l10n.tutorEmptyAction : null,
      onAction: hasRoomBehind(context) ? onAsk : null,
    );
  }
}

class TutorLoading extends StatelessWidget {
  const TutorLoading({super.key, this.onCancel});

  /// Called when the student taps Cancel. Defaults to popping the route;
  /// TutorScreen passes a handler that also cancels an in-flight start (#1449).
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LoadingScreen(),
          const SizedBox(height: 32),
          OutlinedButton.icon(
            onPressed: onCancel ?? () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
            label: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }
}
