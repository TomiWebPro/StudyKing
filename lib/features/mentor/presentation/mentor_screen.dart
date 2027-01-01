// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/features/mentor/presentation/widgets/lesson_duration_control.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/live_voice_dialog.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider;
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show mentorServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/mentor/data/models/mentor_action.dart';
import 'package:studyking/features/mentor/services/mentor_schedule_handler.dart';
import 'package:studyking/features/mentor/services/mentor_planning_intent_resolver.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/mentor/presentation/widgets/reported_feedback_panel.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart'
    show reportedLessonFeedbackProvider;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_extent.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/features/mentor/data/models/chat_message_data.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';

AppLocalizations _localizations(BuildContext context) =>
    AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('en'));

class MentorScreen extends ConsumerStatefulWidget {
  const MentorScreen({super.key});

  @override
  ConsumerState<MentorScreen> createState() => _MentorScreenState();
}

class _MentorScreenState extends ConsumerState<MentorScreen> {
  /// Marks the reply that only says no API key is set.
  static const _noApiKeyId = 'mentor_no_api_key';

  static final _logger = const Logger('MentorScreen');
  late MentorService _mentorService;
  late final TextEditingController _textController;
  late final ScrollController _scrollController;
  late final FocusNode _inputFocusNode;
  final List<ChatMessageData> _messages = [];
  StreamSubscription<String>? _voiceSubscription;
  StreamIterator<String>? _streamIterator;
  bool _isSending = false;
  bool _isLoadingReport = false;
  bool _voiceOutputEnabled = false;
  bool _isInitialized = false;
  bool _initError = false;
  bool _lessonsOpen = false;
  bool _nudgesUnavailable = false;
  bool _isRetrying = false;
  // True once _mentorService was assigned. The service provider can rebuild
  // before the first assignment (e.g. a settings change while initialization
  // is still failing); adopting then would read the uninitialized late field.
  bool _mentorServiceReady = false;
  bool _throttleWasActive = false;
  String? _pendingRetryText;
  Set<String> _failedTurnIds = const {};
  MentorAction? _suggestedAction;
  bool _suggestedActionError = false;
  bool _didInit = false;
  String _studentId = '';
  List<Session> _upcomingLessons = [];
  bool _isLoadingUpcoming = false;
  bool _upcomingError = false;
  Timer? _throttleTimer;
  // Defense-in-depth re-entrancy guard for the reschedule entry paths; the
  // service-side idempotency in MentorScheduleHandler is authoritative.
  final InFlightGuard _rescheduleGuard = InFlightGuard();

  String _rescheduleKey(String sessionId) => 'reschedule:$sessionId';

  /// The progress-report dialog route while it is on the navigator, so the
  /// error handler can close exactly that route instead of blindly popping
  /// the mentor screen itself (#2507).
  Route<dynamic>? _progressReportDialogRoute;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController();
    _scrollController = ScrollController();
    _inputFocusNode = FocusNode();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didInit) {
      _didInit = true;
      _initializeMentor();
    }
  }

  Future<void> _loadUnreadNudges() async {
    try {
      // Only unacted-upon nudges: showing the latest nudges regardless of
      // wasActedUpon replayed the same ones on every Mentor entry (#1254).
      final unactedResult = await _mentorService.getUnactedNudges();
      if (unactedResult.isFailure) {
        _logger.w('Failed to load pending messages', unactedResult.error);
        return;
      }
      // Cap what one entry shows; the rest stay unacted for the next entry.
      final nudges = (unactedResult.data ?? []).take(5).toList();
      if (nudges.isEmpty || !mounted) return;
      // Exactly one copy (#2801): nudges persisted into conversation
      // memory by older builds are already in [_messages] as history;
      // skip nudge-box records whose text is already loaded so the
      // same message never renders twice (history + while-away block).
      final existingContents = _messages.map((m) => m.message.content).toSet();
      final newNudges =
          nudges.where((n) => !existingContents.contains(n.message)).toList();
      if (newNudges.isNotEmpty) {
        final l10n = _localizations(context);
        setState(() {
          final nudgeMessages = newNudges
              .map(
                (n) => ChatMessageData(
                  message: ConversationMessage(
                    id: 'nudge_${n.id}',
                    sessionId: 'mentor',
                    role: MessageRole.system,
                    type: MessageType.text,
                    content: n.message,
                    timestamp: DateTime.now(),
                  ),
                  isComplete: true,
                ),
              )
              .toList();
          _messages.addAll([
            ChatMessageData(
              message: ConversationMessage(
                id: 'while_away',
                sessionId: 'mentor',
                role: MessageRole.system,
                type: MessageType.text,
                content: l10n.whileYouWereAway,
                timestamp: DateTime.now(),
              ),
              isComplete: true,
            ),
            ...nudgeMessages,
            ChatMessageData(
              message: ConversationMessage(
                id: 'while_away_end',
                sessionId: 'mentor',
                role: MessageRole.system,
                type: MessageType.text,
                content: l10n.endOfPendingMessages,
                timestamp: DateTime.now(),
              ),
              isComplete: true,
            ),
          ]);
        });
      }
      // Mark each fetched nudge acted upon so it appears exactly once: the
      // ones already in history were delivered there, the rest just now.
      for (final nudge in nudges) {
        final markResult = await _mentorService.markNudgeActedUpon(nudge.id);
        if (markResult.isFailure) {
          _logger.w('Failed to mark nudge ${nudge.id} as shown', markResult.error);
        }
      }
    } catch (e) {
      _logger.w('Failed to load pending messages', e);
    }
  }

  Future<void> _initializeMentor() async {
    try {
      final studentId =
          ref.read(studentIdServiceProvider).getStudentId().data ?? '';
      _studentId = studentId;
      _mentorService = ref.read(mentorServiceProvider(studentId));
      _mentorServiceReady = true;

      final initResult = await _mentorService.initialize();
      if (initResult.isFailure) {
        _logger.w('Mentor initialization failed', initResult.error);
        if (mounted) {
          setState(() {
            _initError = true;
            _isRetrying = false;
          });
        }
        return;
      }
      // Auxiliary subsystems (nudges, long-term memory) degrade the mentor
      // instead of disabling it: chat stays usable and only the affected
      // feature is reported as unavailable (#2560).
      final initStatus = initResult.data;
      if (initStatus != null && initStatus.isDegraded) {
        _logger.w(
          'Mentor initialized in degraded mode; unavailable subsystems: '
          '${initStatus.unavailableSubsystems.join(', ')}',
        );
      }

      final history = _mentorService.memory.getHistory();
      final loadedMessages = history
          .where(
            (m) =>
                m.role == MessageRole.mentor ||
                m.role == MessageRole.tutor ||
                m.role == MessageRole.student ||
                m.role == MessageRole.system,
          )
          .map((m) => ChatMessageData(message: m, isComplete: true))
          .toList();

      if (mounted) {
        setState(() {
          _isInitialized = true;
          _initError = false;
          _isRetrying = false;
          _nudgesUnavailable = initStatus?.nudgesAvailable == false;
          _messages.addAll(loadedMessages);
        });
        await _loadUnreadNudges();
        if (loadedMessages.isEmpty && _messages.isEmpty) {
          if (mounted) _sendWelcomeMessage();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _refreshCheck();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadUpcomingLessons();
        });
      }
    } catch (e) {
      _logger.w('Mentor initialization failed', e);
      if (mounted) {
        setState(() {
          _initError = true;
          _isRetrying = false;
        });
      }
    }
  }

  /// Adopts a rebuilt [MentorService] (API key/provider or locale change)
  /// without restarting the screen (#1469).
  ///
  /// `mentorServiceProvider` watches `llmServiceProvider` and `l10nProvider`,
  /// so a settings change disposes the old `LlmService` and creates a new
  /// service. Keeping the first instance would leave the screen sending
  /// through a closed client with a stale locale; instead we switch to the
  /// new instance, carry the in-progress conversation into its fresh memory
  /// and initialize it.
  Future<void> _adoptRebuiltMentorService(MentorService next) async {
    if (identical(_mentorService, next)) return;
    final previous = _mentorService;
    _mentorService = next;
    _mentorServiceReady = true;
    final initResult = await next.initialize();
    if (initResult.isFailure) {
      _logger.w('Mentor re-initialization failed', initResult.error);
      if (mounted) {
        setState(() => _initError = true);
      }
      return;
    }
    // The rebuilt service owns a fresh ConversationMemory; replay the
    // conversation so the mentor keeps context across the rebuild. Skip
    // messages already loaded from a persisted session (same id).
    final existingIds = next.memory.messages.map((m) => m.id).toSet();
    next.memory.messages.addAll(
      previous.memory.getHistory().where((m) => !existingIds.contains(m.id)),
    );
    if (mounted) {
      setState(() {
        _initError = false;
        _nudgesUnavailable = initResult.data?.nudgesAvailable == false;
      });
    }
  }

  Future<void> _sendWelcomeMessage() async {
    if (!mounted) return;
    final l10n = _localizations(context);
    final welcome = ConversationMessage(
      id: 'welcome',
      sessionId: 'mentor',
      role: MessageRole.mentor,
      type: MessageType.text,
      content: l10n.mentorWelcomeFull(
        l10n.mentorGreeting,
        l10n.mentorWelcomeBody,
      ),
      timestamp: DateTime.now(),
    );

    if (!mounted) return;
    setState(() {
      _messages.add(ChatMessageData(message: welcome, isComplete: true));
    });
    _scrollToStart();
  }

  void _clearConversation() {
    final l10n = _localizations(context);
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
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _messages.clear();
                _mentorService.memory.clear();
              });
              _sendWelcomeMessage();
            },
            child: Text(l10n.clearConversation),
          ),
        ],
      ),
    );
  }

  void _refreshCheck() {
    _loadSuggestedAction();
  }

  Future<void> _loadSuggestedAction() async {
    try {
      final actionResult = await _mentorService.suggestNextAction();
      if (mounted) {
        setState(() {
          if (actionResult.isFailure) {
            _suggestedAction = null;
            _suggestedActionError = true;
          } else {
            _suggestedAction = actionResult.data;
            _suggestedActionError = false;
          }
        });
      }
    } catch (e) {
      _logger.w('Failed to load suggested action', e);
      if (mounted) {
        setState(() => _suggestedActionError = true);
      }
    }
  }

  Future<void> _loadUpcomingLessons() async {
    if (!mounted) return;
    setState(() => _isLoadingUpcoming = true);
    try {
      final lessonsResult = await _mentorService.getUpcomingLessons();
      if (lessonsResult.isFailure) {
        _logger.w('Failed to load upcoming lessons', lessonsResult.error);
      }
      if (mounted) {
        setState(() {
          // A failed read keeps the last list and offers a retry (#4037).
          if (lessonsResult.isSuccess) {
            _upcomingLessons = lessonsResult.data ?? [];
          }
          _upcomingError = lessonsResult.isFailure;
          _isLoadingUpcoming = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load upcoming lessons', e);
      if (mounted) {
        setState(() {
          _upcomingError = true;
          _isLoadingUpcoming = false;
        });
      }
    }
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _isSending || !_isInitialized) return;

    _textController.clear();

    final userMsg = ConversationMessage(
      id: IdGenerator.generate('user'),
      sessionId: 'mentor',
      role: MessageRole.student,
      type: MessageType.text,
      content: text,
      timestamp: DateTime.now(),
    );

    // The id says why there is no answer, in any language (#4204).
    final mentorMsg = ConversationMessage(
      id: IdGenerator.generate(
        _mentorService.hasApiKey ? 'mentor' : _noApiKeyId,
      ),
      sessionId: 'mentor',
      role: MessageRole.mentor,
      type: MessageType.text,
      content: '',
      timestamp: DateTime.now(),
      isStreaming: true,
    );

    final replyIndex = _messages.length + 1;
    setState(() {
      // A new send supersedes any earlier failure: clear the stale retry
      // banner so it cannot resend the old failed text over this message.
      // If this send fails, the catch below re-arms _pendingRetryText with
      // the new text.
      _pendingRetryText = null;
      _messages.add(ChatMessageData(message: userMsg, isComplete: true));
      _messages.add(ChatMessageData(message: mentorMsg, isComplete: false));
      _isSending = true;
    });
    _scrollToBottom();

    if (!_mentorService.hasApiKey) {
      final l10n = _localizations(context);
      setState(() {
        _messages[replyIndex] = ChatMessageData(
          message: _messages[replyIndex].message.copyWith(
            content: l10n.mentorApiKeyMissing,
            isStreaming: false,
          ),
          isComplete: true,
        );
        _isSending = false;
      });
      _scrollToBottom();
      _inputFocusNode.requestFocus();
      return;
    }

    final buffer = StringBuffer();
    // Iterate explicitly so the composer's stop action can cancel the
    // in-flight reply (#3385); a cancelled iterator ends the loop, keeps the
    // partial text and re-enables the input below.
    final iterator = StreamIterator<String>(_mentorService.chat(text));
    _streamIterator = iterator;
    try {
      while (await iterator.moveNext()) {
        final chunk = iterator.current;
        buffer.write(chunk);
        if (!mounted) return;
        setState(() {
          _messages[replyIndex] = ChatMessageData(
            message: _messages[replyIndex].message.copyWith(
              content: buffer.toString(),
              isStreaming: true,
            ),
            isComplete: false,
          );
        });
        _scrollToBottom();
      }

      if (!mounted) return;
      setState(() {
        _messages[replyIndex] = ChatMessageData(
          message: _messages[replyIndex].message.copyWith(
            content: buffer.toString(),
            isStreaming: false,
          ),
          isComplete: true,
        );
        _isSending = false;
      });
    } catch (e) {
      _logger.w('Failed to send mentor message', e);
      if (!mounted) return;
      _pendingRetryText = text;
      _failedTurnIds = {userMsg.id, mentorMsg.id};
      // The band above tells of the failure and offers the retry, so the
      // transcript keeps the question and no second error (#4296).
      setState(() {
        _messages.removeWhere((item) => item.message.id == mentorMsg.id);
        _isSending = false;
      });
    } finally {
      if (identical(_streamIterator, iterator)) _streamIterator = null;
      _cancelStreamIterator(iterator);
    }
    if (mounted) {
      setState(() {
        _throttleWasActive = _mentorService.wasThrottleActive;
      });
      if (_throttleWasActive) {
        _throttleTimer?.cancel();
        _throttleTimer = Timer(const Duration(seconds: 2), () {
          if (mounted) setState(() => _throttleWasActive = false);
        });
      }
    }
    _scrollToBottom();
    _inputFocusNode.requestFocus();
    await _handlePostChatIntents();
  }

  /// Cancel the active mentor reply stream (#3385). The send loop drains the
  /// cancelled iterator, keeps the partial text and re-enables the composer.
  void _stopStreaming() {
    final iterator = _streamIterator;
    if (iterator == null) return;
    _cancelStreamIterator(iterator);
  }

  /// Cancel the iterator and log errors that surface after cancellation
  /// (e.g. a delayed provider connection drop), so they never become
  /// unhandled async errors.
  void _cancelStreamIterator(StreamIterator<String> iterator) {
    unawaited(iterator.cancel().catchError((Object error) {
      _logger.w('Mentor stream error after cancellation', error);
    }));
  }

  Future<void> _retryLastMessage() async {
    final text = _pendingRetryText;
    if (text == null || text.isEmpty || _isSending) return;
    _pendingRetryText = null;
    _textController.text = text;
    // The retry takes the failed turn's place (#3674).
    setState(() => _messages
        .removeWhere((m) => _failedTurnIds.contains(m.message.id)));
    _sendMessage();
  }

  Future<void> _handlePostChatIntents() async {
    try {
      final schedule = _mentorService.pendingScheduleProposal;
      final plan = _mentorService.pendingPlanProposal;
      final rescheduleSessionId = _mentorService.pendingRescheduleSessionId;

      if (schedule != null) {
        _mentorService.clearPendingSchedule();
        if (!mounted) return;
        await _showScheduleConfirmationDialog(schedule);
      } else if (rescheduleSessionId != null) {
        _mentorService.clearPendingReschedule();
        if (!mounted) return;
        final key = _rescheduleKey(rescheduleSessionId);
        if (_rescheduleGuard.tryEnter(key)) {
          try {
            final l10n = _localizations(context);
            final result = await _mentorService.suggestReschedule(
              rescheduleSessionId,
            );
            final content = result.isSuccess
                ? result.data!
                : (result.error ?? l10n.errorOccurred);
            if (mounted) {
              setState(() {
                _messages.add(
                  ChatMessageData(
                    message: ConversationMessage(
                      id: IdGenerator.generate('resched'),
                      sessionId: 'mentor',
                      role: MessageRole.mentor,
                      type: MessageType.text,
                      content: content,
                      timestamp: DateTime.now(),
                    ),
                    isComplete: true,
                  ),
                );
              });
              _scrollToBottom();
            }
          } finally {
            _rescheduleGuard.leave(key);
          }
        }
      } else if (plan != null) {
        _mentorService.clearPendingPlan();
        if (!mounted) return;
        final l10nCtx = _localizations(context);
        if (plan.goal != null) {
          final handled = await _showRoadmapConfirmationDialog(plan, l10nCtx);
          if (handled) return;
        }
        final msg = _mentorService.planDaysMessage(plan.days);
        if (!mounted) return;
        final msgObj = ConversationMessage(
          id: IdGenerator.generate('plan'),
          sessionId: 'mentor',
          role: MessageRole.mentor,
          type: MessageType.text,
          content: msg,
          timestamp: DateTime.now(),
        );
        setState(() {
          _messages.add(ChatMessageData(message: msgObj, isComplete: true));
        });
        _scrollToBottom();
      }

      // The same SettingsBox gate as the scheduler path (#2800): pass the
      // whole record so the gate can decide by cause, not just type.
      final settings = ref.read(settingsProvider);
      final nudgeResult = await _mentorService.checkWellbeingAndGenerateNudges(
        isNudgeEnabled: (nudge) =>
            settings.allowsNudge(nudge.nudgeType, nudgeId: nudge.id),
      );
      if (nudgeResult.isFailure) {
        _logger.w('Failed to check wellbeing/generate nudges', nudgeResult.error);
      }
      final nudges = nudgeResult.data ?? [];
      if (nudges.isNotEmpty && mounted) {
        setState(() {
          // Key by the persisted nudge id (same scheme as the unread-nudge
          // load above) instead of a wall-clock id: the id is stable per day
          // and cause, so a repeated check de-duplicates rather than stacking
          // duplicate ValueKeys in the message list (#1942).
          final existingIds =
              _messages.map((item) => item.message.id).toSet();
          for (final nudge in nudges) {
            final messageId = 'nudge_${nudge.id}';
            if (!existingIds.add(messageId)) continue;
            _messages.add(
              ChatMessageData(
                message: ConversationMessage(
                  id: messageId,
                  sessionId: 'mentor',
                  role: MessageRole.mentor,
                  type: MessageType.text,
                  content: nudge.message,
                  timestamp: DateTime.now(),
                ),
                isComplete: true,
              ),
            );
          }
        });
        _scrollToBottom();
      }
      _loadSuggestedAction();
      _loadUpcomingLessons();
    } catch (e) {
      _logger.w('Failed to handle post-chat intents', e);
      if (mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context)?.errorOccurred ??
              'An error occurred. Please try again.',
          kind: AppSnackBarKind.error,
        );
      }
    }
  }

  /// Date then time picker for the lesson in the confirmation dialog. Returns
  /// null when the student backs out of either.
  Future<DateTime?> _pickLessonTime(DateTime current) async {
    final today = DateTime.now();
    final first = DateTime(today.year, today.month, today.day);
    final date = await showDatePicker(
      context: context,
      initialDate: current.isBefore(first) ? first : current,
      firstDate: first,
      lastDate: DateTime(today.year + 2, today.month, today.day),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _showScheduleConfirmationDialog(
    ScheduleProposal proposal,
  ) async {
    final l10n = _localizations(context);
    var editableTime = proposal.proposedTime;

    // Topic candidates come from the same repository the LLM tool call
    // resolved against. The dialog books the already-resolved topicId and
    // never re-resolves title text (#2836); a failed read just means no
    // candidates, so Confirm stays disabled.
    final topicsResult = await _mentorService.loadTopicChoices();
    if (topicsResult.isFailure) {
      _logger.w(
        'Failed to load topics for the schedule dialog: ${topicsResult.error}',
      );
    }
    final topics = <MentorTopicCandidate>[...(topicsResult.data ?? const [])];
    final proposalTopic = proposal.topicId == null
        ? null
        : MentorTopicCandidate(
            topicId: proposal.topicId!,
            subjectId: proposal.subjectId ?? '',
            title: proposal.topicTitle,
          );
    if (proposalTopic != null &&
        !topics.any((t) => t.topicId == proposalTopic.topicId)) {
      topics.insert(0, proposalTopic);
    }
    MentorTopicCandidate? selectedTopic = proposalTopic == null
        ? null
        : topics.where((t) => t.topicId == proposalTopic.topicId).firstOrNull;
    if (!mounted) return;

    // Proposals can carry up to 480 minutes (the planning-intent
    // resolver bounds the student's stated duration to 1-480), so the
    // slider spans that same 5-480 range in 5-minute steps. Snap onto
    // that grid so the Slider's value>=min && value<=max assert cannot
    // fire, and reuse the same snap for every later change so the
    // confirmed duration is always the booked duration (#3565).
    int snapDuration(int value) {
      final clamped = value.clamp(
        LessonDurationControl.minMinutes,
        LessonDurationControl.maxMinutes,
      );
      final snapped =
          (clamped / LessonDurationControl.stepMinutes).round() *
          LessonDurationControl.stepMinutes;
      return snapped
          .clamp(
            LessonDurationControl.minMinutes,
            LessonDurationControl.maxMinutes,
          )
          .toInt();
    }

    var editableDuration = snapDuration(proposal.durationMinutes);

    final resultDuration = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.scheduleALesson),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.scheduleTimeLabel(
                        localizedDateTime(editableTime, l10n.localeName),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_calendar),
                    tooltip: l10n.selectDate,
                    onPressed: () async {
                      final picked = await _pickLessonTime(editableTime);
                      if (picked != null && context.mounted) {
                        setDialogState(() => editableTime = picked);
                      }
                    },
                  ),
                ],
              ),
              if (!editableTime.isAfter(DateTime.now()))
                Text(
                  l10n.scheduleTimeInPast,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 8),
              LessonDurationControl(
                minutes: editableDuration,
                onChanged: (value) => setDialogState(
                  () => editableDuration = snapDuration(value),
                ),
              ),
              const SizedBox(height: 8),
              if (topics.isEmpty)
                Text(l10n.mentorNoSubjects)
              else
                Builder(builder: (context) {
                  final dropdown = safeDropdown<MentorTopicCandidate>(
                    items: [
                      for (final topic in topics)
                        DropdownMenuItem(
                          value: topic,
                          child: Text(topic.title),
                        ),
                    ],
                    current: selectedTopic,
                  );
                  return DropdownButtonFormField<MentorTopicCandidate>(
                    initialValue: dropdown.value,
                    decoration: InputDecoration(
                      labelText: l10n.mentorSchedulePickTopic,
                      border: const OutlineInputBorder(),
                    ),
                    items: dropdown.items,
                    onChanged: (topic) =>
                        setDialogState(() => selectedTopic = topic),
                  );
                }),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              // Unresolved topic = no booking: the handler refuses a
              // proposal without a resolved topicId anyway (fail closed).
              onPressed: selectedTopic == null ||
                      !editableTime.isAfter(DateTime.now())
                  ? null
                  : () => Navigator.of(ctx).pop(
                        snapDuration(editableDuration),
                      ),
              child: Text(l10n.confirm),
            ),
          ],
        ),
      ),
    );

    final confirmedTopic = selectedTopic;
    if (resultDuration != null && confirmedTopic != null && mounted) {
      final l10n = _localizations(context);
      final updatedProposal = ScheduleProposal(
        topicTitle: confirmedTopic.title,
        topicId: confirmedTopic.topicId,
        subjectId:
            confirmedTopic.subjectId.isEmpty ? null : confirmedTopic.subjectId,
        proposedTime: editableTime,
        durationMinutes: resultDuration,
      );
      final result = await _mentorService.confirmSchedule(updatedProposal);
      final content = result.isSuccess
          ? result.data!
          : (result.error ?? l10n.errorOccurred);
      if (mounted) {
        setState(() {
          _messages.add(
            ChatMessageData(
              message: ConversationMessage(
                id: IdGenerator.generate('sched'),
                sessionId: 'mentor',
                role: MessageRole.mentor,
                type: MessageType.text,
                content: content,
                timestamp: DateTime.now(),
              ),
              isComplete: true,
            ),
          );
        });
        _scrollToBottom();
      }
    }
  }

  Future<bool> _showRoadmapConfirmationDialog(
    PlanProposal plan,
    AppLocalizations l10nCtx,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10nCtx.createRoadmap),
        content: Text(l10nCtx.mentorPlanDaysPrompt(plan.days)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10nCtx.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10nCtx.createRoadmap),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      // Defensive: the only caller (_handlePostChatIntents) opens this dialog
      // only for a non-null goal, and MentorPlanningIntentResolver trims a
      // blank goal to null, so neither branch is reachable today. Kept so a
      // future caller can never crash on `plan.goal!`.
      final goal = plan.goal;
      if (goal == null || goal.trim().isEmpty) {
        _logger.w('Roadmap creation skipped: plan goal is missing');
        return false;
      }
      final result = await ref
          .read(plannerProvider.notifier)
          .createRoadmap(
            goal: goal,
            days: plan.days,
            l10n: l10nCtx,
            subjectId: plan.subjectId,
          );
      // Only claim the roadmap exists when creation actually succeeded.
      final content = result.isSuccess && result.data != null
          ? l10nCtx.roadmapCreated(goal)
          : l10nCtx.failedToCreateRoadmap;
      final msgObj = ConversationMessage(
        id: IdGenerator.generate('roadmap'),
        sessionId: 'mentor',
        role: MessageRole.mentor,
        type: MessageType.text,
        content: content,
        timestamp: DateTime.now(),
      );
      if (mounted) {
        setState(() {
          _messages.add(ChatMessageData(message: msgObj, isComplete: true));
        });
        _scrollToBottom();
      }
      return true;
    }
    return false;
  }

  void _scrollToBottom() {
    _scrollToEdge(toStart: false);
  }

  /// Scrolls to the visual start of the message list.
  ///
  /// The list is reversed, so offset 0 is the visual *end*: the welcome
  /// message would otherwise open scrolled to its last lines at large text
  /// scales (#239). `maxScrollExtent` is the visual start.
  void _scrollToStart() {
    _scrollToEdge(toStart: true);
    // Content built right after init (cards above the list) can still change
    // the extent for a frame or two; re-pin while it settles.
    _keepAtStart();
  }

  void _scrollToEdge({required bool toStart}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        final target = toStart
            ? _scrollController.position.maxScrollExtent
            : _scrollController.position.minScrollExtent;
        final reduceMotion =
            ref.read(settingsProvider).reduceMotion ||
            MediaQuery.disableAnimationsOf(context);
        if (reduceMotion) {
          _scrollController.jumpTo(target);
        } else {
          _scrollController.animateTo(
            target,
            duration: Timeouts.ms100,
            curve: Curves.easeOut,
          );
        }
      }
    });
  }

  /// Re-pins to the visual start for a bounded number of frames.
  void _keepAtStart([int remaining = 2]) {
    if (remaining <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if ((target - _scrollController.position.pixels).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
      _keepAtStart(remaining - 1);
    });
  }

  Widget? _buildVoiceButton() {
    final voiceService = ref.read(voiceServiceProvider);
    final l10n = _localizations(context);
    if (!voiceService.isAvailable) return null;

    return IconButton(
      icon: Icon(
        voiceService.isListening ? Icons.mic : Icons.mic_none,
        color: voiceService.isListening
            ? Theme.of(context).colorScheme.error
            : null,
      ),
      tooltip: l10n.voiceInput,
      onPressed: () async {
        if (voiceService.isListening) {
          await voiceService.stopListening();
          if (mounted) setState(() {});
        } else {
          final voiceResult = await voiceService.startListening(
            localeName: l10n.localeName,
          );
          // startListening awaits engine/mic initialization, which can take
          // arbitrarily long. The screen may be disposed meanwhile (tab
          // switch), and subscribing then would leak a listener onto a dead
          // State and write to the disposed text controller (#2371).
          if (!mounted) return;
          if (voiceResult.isFailure) {
            showAppSnackBar(
              context,
              l10n.voiceStartFailed,
              kind: AppSnackBarKind.error,
            );
            return;
          }
          _voiceSubscription?.cancel();
          _voiceSubscription = voiceService.transcribedText.listen((text) {
            _textController.text = text;
            _textController.selection = TextSelection.fromPosition(
              TextPosition(offset: text.length),
            );
          });
          setState(() {});
        }
      },
    );
  }

  @override
  void dispose() {
    _throttleTimer?.cancel();
    _voiceSubscription?.cancel();
    final iterator = _streamIterator;
    if (iterator != null) _cancelStreamIterator(iterator);
    _textController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = _localizations(context);

    // A locale or LLM-config change rebuilds the mentor service provider and
    // disposes the old LlmService; adopt the rebuilt instance so later sends
    // never use the disposed one (#1469).
    ref.listen<MentorService>(mentorServiceProvider(_studentId), (_, next) {
      // Until _initializeMentor assigned the service there is nothing to
      // carry over; adopting here crashed with a LateInitializationError
      // when initialization had failed (mentor init error path).
      if (!_mentorServiceReady) return;
      unawaited(_adoptRebuiltMentorService(next));
    });

    return Scaffold(
      appBar: ScreenAppBar(
        // The greeting title is a fixed one-liner in every locale, so do
        // not reserve a second line at large text scales.
        toolbarHeight: ScreenAppBar.heightFor(context, titleLines: 1),
        titleLines: 1,
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: N77Head(l10n.mentorGreeting),
        commands: [
          AppBarAction(
            Icons.analytics_outlined,
            l10n.progressReport,
            _isLoadingReport ? null : _showProgressReport,
            primary: true,
          ),
          if (_isInitialized)
            AppBarAction(
              Icons.graphic_eq,
              l10n.liveVoice,
              _isSending
                  ? null
                  : () => showLiveVoice(
                      context,
                      ref,
                      _messages
                          .where((m) => m.isComplete)
                          .map((m) => m.message)
                          .where((m) => m.isLiveVoiceContext)
                          .map((m) => m.liveVoiceTurn),
                      clock: ref.read(clockProvider),
                    ),
            ),
          if (_isInitialized)
            AppBarAction(
              _voiceOutputEnabled ? Icons.volume_up : Icons.volume_off,
              l10n.readAloud,
              () {
                setState(() {
                  _voiceOutputEnabled = !_voiceOutputEnabled;
                  if (!_voiceOutputEnabled) {
                    ref.read(voiceServiceProvider).stopSpeaking();
                  }
                });
              },
              primary: true,
              selected: _voiceOutputEnabled,
            ),
          AppBarAction(
            Icons.help_outline,
            l10n.mentorHelpTitle,
            () => _showMentorHelpDialog(context),
          ),
          AppBarAction(
            Icons.refresh,
            l10n.clearConversation,
            _isInitialized && !_isSending ? _clearConversation : null,
          ),
        ],
      ),
      body: FocusTraversalGroup(
        // Makes the FocusTraversalOrder below count (#3440).
        policy: OrderedTraversalPolicy(),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveUtils.paddedFormWidth(context),
            ),
            child: Column(
              children: [
                if (_initError)
                  Expanded(child: _buildInitErrorCard(l10n))
                else if (!_isInitialized)
                  const Expanded(child: LoadingScreen())
                else ...[
                  if (_suggestedAction != null &&
                      _messages.any((item) => item.message.role == MessageRole.student))
                    _buildSuggestedActionCard(l10n)
                  else if (_suggestedActionError)
                    _buildLoadError(
                      l10n,
                      onRetry: () {
                        setState(() => _suggestedActionError = false);
                        _loadSuggestedAction();
                      },
                      onDismiss: () =>
                          setState(() => _suggestedActionError = false),
                    ),
                  if (_upcomingError)
                    _buildLoadError(
                      l10n,
                      onRetry: () {
                        setState(() => _upcomingError = false);
                        unawaited(_loadUpcomingLessons());
                      },
                      onDismiss: () => setState(() => _upcomingError = false),
                    ),
                  if (_pendingRetryText != null) _buildRetryBanner(l10n),
                  if (!_isLoadingUpcoming && _upcomingLessons.isNotEmpty)
                    _buildRescheduleSection(l10n),
                  _buildReportedFeedbackSection(),
                  _talk(
                    _buildMessageList(
                      ref.watch(settingsProvider).reduceMotion ||
                          MediaQuery.disableAnimationsOf(context),
                    ),
                  ),
                  if (_throttleWasActive)
                    Semantics(
                      liveRegion: true,
                      excludeSemantics: true,
                      label: l10n.pleaseWait,
                      child: _buildInlineStatusBand(
                        bandKey: const ValueKey('mentorThrottleBand'),
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.7),
                        verticalPadding: 4,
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
                ],
                if (_nudgesUnavailable)
                  Semantics(
                    liveRegion: true,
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
                        children: [
                          Icon(
                            Icons.notifications_off_outlined,
                            size: 14,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              l10n.mentorNudgesUnavailable,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                FocusTraversalOrder(
                  order: const NumericFocusOrder(1),
                  child: StreamBuilder<bool>(
                    stream: ref.watch(voiceServiceProvider).listeningState,
                    builder: (context, _) => ConversationInput(
                      controller: _textController,
                      focusNode: _inputFocusNode,
                      isEnabled: _isInitialized,
                      isLoading: _isSending,
                      hintText: _initError
                          ? l10n.mentorInitFailedHint
                          : ResponsiveUtils.breakpointOf(context).isXs &&
                                MediaQuery.textScalerOf(context).scale(16) > 16
                          ? l10n.mentorShortHint
                          : l10n.askMentorAnything,
                      sendTooltip: l10n.send,
                      onSend: _sendMessage,
                      onStop: _isSending ? _stopStreaming : null,
                      leading: _buildVoiceButton(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInitErrorCard(AppLocalizations l10n) {
    return ErrorRetryWidget(
      title: l10n.mentorLoadFailed,
      message: l10n.checkApiSettingsHint,
      retrying: _isRetrying,
      onRetry: () {
        setState(() => _isRetrying = true);
        _initializeMentor();
      },
      secondaryAction: OutlinedButton.icon(
        onPressed: () => Navigator.pushNamed(context, AppRoutes.apiConfig),
        icon: const Icon(Icons.settings),
        label: Text(l10n.goToSettings),
      ),
    );
  }

  void _showMentorHelpDialog(BuildContext ctx) {
    final theme = Theme.of(ctx);
    final l10n = _localizations(ctx);
    showDialog(
      context: ctx,
      builder: (context) => AlertDialog(
        semanticLabel: l10n.mentorHelpTitle,
        title: Row(
          children: [
            Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Flexible(child: Text(l10n.mentorHelpTitle)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.mentorCapabilitiesIntro,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              _helpCapabilityRow(
                theme,
                Icons.trending_up,
                l10n.mentorCapabilityProgress,
              ),
              const SizedBox(height: 8),
              _helpCapabilityRow(
                theme,
                Icons.schedule,
                l10n.mentorCapabilitySchedule,
              ),
              const SizedBox(height: 8),
              _helpCapabilityRow(
                theme,
                Icons.map_outlined,
                l10n.mentorCapabilityPlan,
              ),
              const SizedBox(height: 8),
              _helpCapabilityRow(
                theme,
                Icons.emoji_events,
                l10n.mentorCapabilityMotivate,
              ),
              const SizedBox(height: 8),
              _helpCapabilityRow(
                theme,
                Icons.lightbulb_outline,
                l10n.mentorCapabilityTopics,
              ),
              const SizedBox(height: 8),
              _helpCapabilityRow(
                theme,
                Icons.notifications_outlined,
                l10n.mentorCapabilityNudge,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  Widget _helpCapabilityRow(ThemeData theme, IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: AppIconSize.inline, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    );
  }

  void _suggestTopicsInput() {
    final l10n = _localizations(context);
    _textController.text = l10n.mentorHelpTopicsHint;
    _sendMessage();
  }

  Widget _buildSuggestedActionCard(AppLocalizations l10n) {
    return Padding(
      padding: ResponsiveUtils.screenPadding(context),
      child: Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.lightbulb_outline,
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _suggestedAction!.message,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: l10n.dismiss,
                onPressed: () => setState(() => _suggestedAction = null),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadError(
    AppLocalizations l10n, {
    required VoidCallback onRetry,
    required VoidCallback onDismiss,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: ResponsiveUtils.screenPadding(context),
      child: Card(
        color: cs.errorContainer,
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  l10n.errorOccurred,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
              OverflowBar(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: cs.onErrorContainer,
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: cs.onErrorContainer),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.retry),
                  ),
                  IconButton(
                    color: cs.onErrorContainer,
                    icon: const Icon(Icons.close),
                    tooltip: l10n.dismiss,
                    onPressed: onDismiss,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Inline status band shared by the retry and throttling notices (#237).
  ///
  /// The band follows the screen content gutter instead of a fixed 16 px
  /// inset, so its fill matches the app bar/form column and its icon/text
  /// line up with chat bubbles and cards at every width (12 px on phones,
  /// 32 px at desktop inside the 840 px form column).
  Widget _buildInlineStatusBand({
    required Key bandKey,
    required Color color,
    required Widget child,
    double verticalPadding = 8,
  }) {
    return Padding(
      // Horizontal gutter only: the band joins the screen's content column
      // without adding vertical bulk that would overflow at large text.
      padding: EdgeInsets.symmetric(
        horizontal: ResponsiveUtils.screenPadding(context).left,
      ),
      child: Container(
        key: bandKey,
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: verticalPadding),
        color: color,
        child: child,
      ),
    );
  }

  Widget _buildRetryBanner(AppLocalizations l10n) {
    final cs = Theme.of(context).colorScheme;
    final icon = Icon(
      Icons.error_outline,
      size: AppIconSize.inline,
      color: cs.onErrorContainer,
    );
    final messageText = Text(
      l10n.mentorMessageFailed,
      // Bounded so an extreme text scale can never squeeze the band past the
      // viewport; the full sentence stays in the band's semantics label.
      maxLines: 4,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: cs.onErrorContainer,
      ),
    );
    final action = TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: cs.onErrorContainer),
      onPressed: _retryLastMessage,
      icon: const Icon(Icons.refresh, size: AppIconSize.inline),
      label: Text(l10n.retry),
    );
    // At large text the words take the line and the button stands under them,
    // or the sentence would be broken inside its words (#4274).
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 20;
    final words = Row(
      children: [
        icon,
        const SizedBox(width: 8),
        Expanded(child: messageText),
        if (!stacked) action,
      ],
    );
    // The whole banner is one action, so the button label isn't repeated.
    return Semantics(
      container: true,
      liveRegion: true,
      button: true,
      excludeSemantics: true,
      label: '${l10n.mentorMessageFailed} ${l10n.retry}',
      onTap: _retryLastMessage,
      child: _buildInlineStatusBand(
        bandKey: const ValueKey('mentorRetryBand'),
        color: cs.errorContainer,
        child: stacked
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [words, action],
              )
            : words,
      ),
    );
  }

  Future<void> _onRescheduleLesson(Session lesson) async {
    final key = _rescheduleKey(lesson.id);
    // Defense-in-depth (#2299): a double tap must not reach the service
    // twice; MentorScheduleHandler is idempotent per session regardless.
    if (!_rescheduleGuard.tryEnter(key)) return;
    setState(() {});
    try {
      final l10n = _localizations(context);
      final result = await _mentorService.suggestReschedule(lesson.id);
      final content = result.isSuccess
          ? result.data!
          : (result.error ?? l10n.errorOccurred);
      if (mounted) {
        setState(() {
          _messages.add(
            ChatMessageData(
              message: ConversationMessage(
                id: IdGenerator.generate('resched'),
                sessionId: 'mentor',
                role: MessageRole.mentor,
                type: MessageType.text,
                content: content,
                timestamp: DateTime.now(),
              ),
              isComplete: true,
            ),
          );
        });
        _scrollToBottom();
      }
    } catch (e) {
      _logger.w('Failed to suggest reschedule', e);
      if (mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context)?.errorOccurred ??
              'An error occurred. Please try again.',
          kind: AppSnackBarKind.error,
        );
      }
    } finally {
      _rescheduleGuard.leave(key);
      if (mounted) setState(() {});
    }
  }

  Widget _buildRescheduleSection(AppLocalizations l10n) {
    if (_upcomingLessons.isEmpty) return const SizedBox.shrink();
    // Where enlarged or cramped, the lessons fold to their heading so the
    // conversation keeps its room (#4285).
    final tight =
        !hasRoomBehind(context) &&
        (MediaQuery.textScalerOf(context).scale(16) > 20 ||
            MediaQuery.sizeOf(context).height < 560);
    final open = !tight || _lessonsOpen;
    final heading = Row(
      children: [
        Icon(
          Icons.event_repeat,
          size: AppIconSize.inline,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            l10n.upcomingLessons,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: AppWeight.title,
            ),
          ),
        ),
        if (tight) Icon(open ? Icons.expand_less : Icons.expand_more),
      ],
    );
    final card = Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (tight)
              Semantics(
                button: true,
                expanded: open,
                child: InkWell(
                  onTap: () => setState(() => _lessonsOpen = !_lessonsOpen),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: heading,
                  ),
                ),
              )
            else
              heading,
            if (open) ...[
              const SizedBox(height: 8),
              ..._upcomingLessons.take(3).map((lesson) {
                final title =
                    lesson.tutorMetadata?.topicTitle ??
                    lesson.topicId ??
                    l10n.unknown;
                final timeStr = localizedDateTime(
                  lesson.startTime,
                  l10n.localeName,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    spacing: 8,
                    overflowSpacing: 4,
                    children: [
                      Text(
                        '$title — $timeStr',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      TextButton.icon(
                        onPressed:
                            _rescheduleGuard.isInFlight(
                              _rescheduleKey(lesson.id),
                            )
                            ? null
                            : () => _onRescheduleLesson(lesson),
                        icon: const Icon(
                          Icons.refresh,
                          size: AppIconSize.small,
                        ),
                        label: Text(l10n.rescheduleLesson),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: VisualDensity.standard,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
    return Padding(
      padding: ResponsiveUtils.screenPadding(context),
      // Opened where room is short, the list scrolls within a third of it.
      child: !tight || !open
          ? card
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.35,
              ),
              child: SingleChildScrollView(child: card),
            ),
    );
  }

  Widget _buildReportedFeedbackSection() {
    final reported = ref.watch(reportedLessonFeedbackProvider);
    if (!reported.hasValue || reported.value!.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: ResponsiveUtils.screenPadding(context),
      child: const ReportedFeedbackPanel(),
    );
  }


  /// Writes what the mentor offered into the field. The student sends it, as it
  /// is or with more to it.
  void _suggest(String words) {
    _textController.value = TextEditingValue(
      text: words,
      selection: TextSelection.collapsed(offset: words.length),
    );
    _inputFocusNode.requestFocus();
  }

  /// Whether nothing has been said but the first words.
  bool get _isFresh =>
      _messages.length == 1 && _messages.single.message.id == 'welcome';

  /// The room for what is said. Beside the room of 2077 the words of a new talk
  /// take what they need, and the field to answer in stands right below them; it
  /// goes down to the foot of the page when the talk begins.
  Widget _talk(Widget said) {
    if (!N77Extent.of(context)) return Expanded(child: said);
    final still =
        ref.watch(settingsProvider).reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    return Flexible(
      // It cannot take no time at all: it would be laid out while it is.
      child: still
          ? said
          : AnimatedSize(
              duration: N77Motion.panel,
              curve: N77Motion.curve,
              alignment: Alignment.topCenter,
              child: said,
            ),
    );
  }

  Widget _buildMessageList(bool reduceMotion) {
    final l10n = _localizations(context);
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: _isFresh && N77Extent.of(context) ? 1 : null,
      child: ListView.builder(
        controller: _scrollController,
        reverse: true,
        shrinkWrap: true,
        // There is room enough below a large title.
        padding: EdgeInsets.only(
          top: N77Head.of(context) == null ? 8 : 0,
          bottom: 8,
        ),
        itemCount: _messages.length,
        itemBuilder: (context, offset) {
          final index = _messages.length - offset - 1;
          final chatMsg = _messages[index];
          return _AnimatedMessageItem(
                key: ValueKey(chatMsg.message.id),
                reduceMotion: reduceMotion,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ChatBubble(
                      message: chatMsg.message,
                      bubble: true,
                      reduceMotion: reduceMotion,
                      onAsk: _isInitialized ? _suggest : null,
                      onSpeak:
                          chatMsg.message.role == MessageRole.mentor &&
                              _voiceOutputEnabled &&
                              !chatMsg.message.isStreaming &&
                              chatMsg.message.content.isNotEmpty
                          ? () => ref
                                .read(voiceServiceProvider)
                                .speak(
                                  chatMsg.message.content,
                                  localeName: l10n.localeName,
                                )
                          : null,
                    ),
                    if (chatMsg.isComplete &&
                        chatMsg.message.role == MessageRole.mentor &&
                        chatMsg.message.id.startsWith(_noApiKeyId))
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: () => Navigator.pushNamed(
                            context,
                            AppRoutes.apiConfig,
                          ),
                          icon: const Icon(Icons.settings),
                          label: Text(l10n.goToSettings),
                        ),
                      ),
                    // A new talk offers where to begin (#238).
                    if (_isFresh && !hasRoomBehind(context))
                      Padding(
                        padding: ResponsiveUtils.screenPadding(context),
                        child: MentorCapabilities(
                          onSchedule: () {
                            _textController.text = l10n.mentorHelpScheduleHint;
                            _sendMessage();
                          },
                          onProgress: _showProgressReport,
                          onTopics: _suggestTopicsInput,
                        ),
                      ),
                  ],
                ),
          );
        },
      ),
    );
  }

  Future<void> _showProgressReport() async {
    if (!_isInitialized || _isLoadingReport) return;
    setState(() => _isLoadingReport = true);

    final l10n = _localizations(context);
    try {
      final localeName = l10n.localeName;
      final topicRepo = ref.read(topicRepositoryProvider);
      final reportResult = await _mentorService.getProgressReport();
      if (reportResult.isFailure || reportResult.data == null) {
        if (!mounted) return;
        showAppSnackBar(
          context,
          l10n.errorOccurred,
          kind: AppSnackBarKind.error,
        );
        return;
      }
      final report = reportResult.data!;

      final topicTitles = <String, String>{};
      for (final wt in report.weakTopics) {
        final result = await topicRepo.get(wt.topicId);
        topicTitles[wt.topicId] = result.data?.title ?? l10n.unknown;
      }

      if (!mounted) return;

      try {
        await showDialog<void>(
          context: context,
          builder: (ctx) {
            _progressReportDialogRoute = ModalRoute.of(ctx);
            final theme = Theme.of(ctx);
            final l10n = _localizations(ctx);
            return AlertDialog(
              semanticLabel: l10n.progressReport,
              title: Row(
                children: [
                  Icon(Icons.analytics, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Flexible(child: Text(l10n.progressReport)),
                ],
              ),
              content: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _reportSectionHeader(
                      ctx,
                      Icons.track_changes,
                      l10n.mentorAccuracy,
                    ),
                    if (report.totalAttempts == 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: AppIconSize.inline,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.mentorNoPracticeDataShort,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      ClipRRect(
                        borderRadius: AppRadius.circularXs,
                        child: LinearProgressIndicator(
                          value: (report.accuracy / 100).clamp(0.0, 1.0),
                          minHeight: AppTheme.regularProgressHeight,
                          borderRadius: AppTheme.progressRadius,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation(
                            report.accuracy >= 70
                                ? theme.colorScheme.primary
                                : report.accuracy >= 40
                                ? theme.colorScheme.tertiary
                                : theme.colorScheme.error,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${formatPercent(report.accuracy, localeName)} '
                        '(${formatDecimal(report.correctAttempts.toDouble(), localeName)}/'
                        '${formatDecimal(report.totalAttempts.toDouble(), localeName)} '
                        '${l10n.mentorCompletedLessons('').split(':').first})',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 16),
                    _reportStatRow(
                      ctx,
                      Icons.timer_outlined,
                      l10n.mentorTotalStudyTime(
                        formatDecimal(
                          report.totalStudyTimeHours.toDouble(),
                          localeName,
                          minFractionDigits: 1,
                          maxFractionDigits: 1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _reportStatRow(
                      ctx,
                      Icons.trending_up,
                      l10n.mentorWeeklyActivity(
                        formatDecimal(
                          report.weeklyActivity.toDouble(),
                          localeName,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _reportStatRow(
                      ctx,
                      Icons.check_circle,
                      l10n.mentorCompletedLessons(
                        formatDecimal(
                          report.completedLessons.toDouble(),
                          localeName,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _reportStatRow(
                      ctx,
                      Icons.book_outlined,
                      l10n.mentorTopicsStudied(
                        formatDecimal(
                          report.topicsStudied.toDouble(),
                          localeName,
                        ),
                      ),
                    ),
                    if (report.weakTopics.isNotEmpty) ...[
                      const Divider(height: 24),
                      _reportSectionHeader(
                        ctx,
                        Icons.warning_amber_rounded,
                        l10n.weakAreas,
                      ),
                      ...report.weakTopics
                          .take(3)
                          .map(
                            (topic) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.error_outline,
                                color: theme.colorScheme.error,
                                size: AppIconSize.inline,
                              ),
                              title: Text(
                                topicTitles[topic.topicId] ?? l10n.unknown,
                                style: theme.textTheme.bodyMedium,
                              ),
                              trailing: StatusBadge(
                                label: formatPercent(
                                  topic.accuracy * 100,
                                  localeName,
                                ),
                                foreground: theme.colorScheme.onErrorContainer,
                                background: theme.colorScheme.errorContainer,
                              ),
                              onTap: () async {
                                final navigator = Navigator.of(context);
                                Navigator.of(ctx).pop();
                                try {
                                  final topicResult = await topicRepo.get(
                                    topic.topicId,
                                  );
                                  final subjectId = topicResult.data?.subjectId;
                                  if (subjectId != null &&
                                      subjectId.isNotEmpty) {
                                    if (!context.mounted) return;
                                    navigator.pushNamed(
                                      AppRoutes.practiceSession,
                                      arguments: PracticeSessionArgs(
                                        subjectId: subjectId,
                                        topicId: topic.topicId,
                                      ),
                                    );
                                  } else {
                                    if (!mounted) return;
                                    showAppSnackBar(
                                      context,
                                      l10n.unableToResolveSubject,
                                      kind: AppSnackBarKind.error,
                                    );
                                  }
                                } catch (e) {
                                  _logger.w(
                                    'Failed to resolve subject for practice launch',
                                    e,
                                  );
                                  if (!mounted) return;
                                  showAppSnackBar(
                                    context,
                                    l10n.unableToResolveSubject,
                                    kind: AppSnackBarKind.error,
                                  );
                                }
                              },
                            ),
                          ),
                    ],
                    if (report.badges.isNotEmpty) ...[
                      const Divider(height: 24),
                      _reportSectionHeader(
                        ctx,
                        Icons.emoji_events,
                        l10n.mentorBadges,
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: report.badges
                            .map(
                              (badge) => Semantics(
                                label: (badge['name'] as String?) ?? '',
                                child: Chip(
                                  avatar: Icon(
                                    Icons.emoji_events,
                                    size: AppIconSize.inline,
                                    color: theme.colorScheme.secondary,
                                  ),
                                  label: Text(
                                    (badge['name'] as String?) ?? '',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    if (report.recommendations.isNotEmpty) ...[
                      const Divider(height: 24),
                      _reportSectionHeader(
                        ctx,
                        Icons.lightbulb_outline,
                        l10n.mentorRecommendationsSection,
                      ),
                      ...report.recommendations
                          .take(3)
                          .map(
                            (rec) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.mentorBulletPoint,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                  Expanded(
                                    child: Text(
                                      (rec['message'] as String?) ?? '',
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(l10n.close),
                ),
              ],
            );
          },
        );
      } catch (e) {
        _logger.w('Failed to show mentor progress report dialog', e);
        if (!mounted) return;
        showAppSnackBar(
          context,
          l10n.mentorProgressReportError,
          kind: AppSnackBarKind.error,
        );
      }
    } catch (e) {
      _logger.w('Failed to load mentor progress report', e);
      if (!mounted) return;
      // Never pop blindly: when the failure happens before the dialog is
      // pushed (or after it was already closed) a bare pop closed the mentor
      // screen itself. Remove exactly the progress-report dialog route, and
      // only while it is still active (#2507).
      final dialogRoute = _progressReportDialogRoute;
      _progressReportDialogRoute = null;
      if (dialogRoute != null && dialogRoute.isActive) {
        Navigator.of(context, rootNavigator: true).removeRoute(dialogRoute);
      }
      if (mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context)?.mentorProgressReportError ??
              'Unable to generate progress report. Please try again later.',
          kind: AppSnackBarKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingReport = false);
    }
  }

  Widget _reportSectionHeader(
    BuildContext context,
    IconData icon,
    String title,
  ) {
    return SectionHeader(icon: icon, title: title);
  }

  Widget _reportStatRow(BuildContext context, IconData icon, String text) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          Icon(
            icon,
            size: AppIconSize.small,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedMessageItem extends StatefulWidget {
  final Widget child;
  final bool reduceMotion;

  const _AnimatedMessageItem({
    super.key,
    required this.child,
    this.reduceMotion = false,
  });

  @override
  State<_AnimatedMessageItem> createState() => _AnimatedMessageItemState();
}

class _AnimatedMessageItemState extends State<_AnimatedMessageItem>
    with SingleTickerProviderStateMixin {
  // Nullable: the controller only exists while motion is allowed. Message
  // items are keyed by message id, so State survives a reduce-motion toggle
  // (settings provider re-read on every rebuild, or an OS animation change);
  // didUpdateWidget must create/dispose it to match.
  AnimationController? _controller;
  Animation<double>? _animation;

  void _startAnimation() {
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _animation = CurvedAnimation(parent: _controller!, curve: Curves.easeIn);
    _controller!.forward();
  }

  void _stopAnimation() {
    _controller?.dispose();
    _controller = null;
    _animation = null;
  }

  @override
  void initState() {
    super.initState();
    if (!widget.reduceMotion) {
      _startAnimation();
    }
  }

  @override
  void didUpdateWidget(_AnimatedMessageItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reduceMotion == widget.reduceMotion) return;
    if (widget.reduceMotion) {
      _stopAnimation();
    } else {
      _startAnimation();
    }
  }

  @override
  void dispose() {
    _stopAnimation();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = _animation;
    if (widget.reduceMotion || animation == null) return widget.child;
    return FadeTransition(opacity: animation, child: widget.child);
  }
}

/// The three things a new talk can start with.
class MentorCapabilities extends StatelessWidget {
  const MentorCapabilities({
    super.key,
    required this.onSchedule,
    required this.onProgress,
    required this.onTopics,
  });

  final VoidCallback onSchedule;
  final VoidCallback onProgress;
  final VoidCallback onTopics;

  @override
  Widget build(BuildContext context) {
    final l10n = _localizations(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final available = constraints.maxWidth;
        final columns = ((available + gap) / (144 * scale + gap))
            .floor()
            .clamp(1, 3);
        final width = ((available - gap * (columns - 1)) / columns)
            .clamp(0.0, 160 * scale);
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (icon, label, action) in [
              (Icons.schedule, l10n.mentorCapabilityScheduleShort, onSchedule),
              (Icons.trending_up, l10n.mentorCapabilityProgressShort, onProgress),
              (Icons.lightbulb_outline, l10n.mentorCapabilityTopicsShort, onTopics),
            ])
              SizedBox(
                width: width,
                child: _buildFeatureChip(context, icon, label, action),
              ),
          ],
        );
      },
    );
  }

  Widget _buildFeatureChip(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return ActionChip(
      materialTapTargetSize: MaterialTapTargetSize.padded,
      // The height of a chip counts on text of the normal size (#4339).
      labelPadding: EdgeInsets.symmetric(
        horizontal: 4,
        vertical: math.max(0, MediaQuery.textScalerOf(context).scale(6) - 6),
      ),
      avatar: Icon(
        icon,
        size: ResponsiveUtils.iconSize(context, AppIconSize.small),
      ),
      label: SizedBox(
        width: double.infinity,
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
      ),
      onPressed: onTap,
    );
  }
}
