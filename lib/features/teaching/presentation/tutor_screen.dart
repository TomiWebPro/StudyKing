import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show llmAgentProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/services/prerequisite_check_service.dart';
import 'package:studyking/features/teaching/providers/teaching_providers.dart'
    show tutorServiceProvider;
import '../../../l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/responsive.dart';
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
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';

class TutorScreen extends ConsumerStatefulWidget {
  final String topicId;
  final String topicTitle;
  final String subjectId;
  final int durationMinutes;
  final TutorService? tutorService;
  final String? scheduledSessionId;

  /// Optional pre-roll prompt injected into the conversation after the initial
  /// greeting so the tutor can pick up from a specific student context (e.g.
  /// "I'm stuck on practice question q42 …"). Carried over from the launching
  /// screen so the mentor never has to ask the student to re-describe the
  /// question.
  final String? initialPrompt;

  const TutorScreen({
    super.key,
    required this.topicId,
    required this.topicTitle,
    required this.subjectId,
    this.durationMinutes = Timeouts.defaultLessonDurationMinutes,
    this.tutorService,
    this.scheduledSessionId,
    this.initialPrompt,
  });

  @override
  ConsumerState<TutorScreen> createState() => _TutorScreenState();
}

class _TutorScreenState extends ConsumerState<TutorScreen>
    with AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('TutorScreen');
  // Not `final`: the Retry button re-runs `_initializeTutor()` after a
  // failed init, so the field must be re-assignable (re-read from the
  // provider or `widget.tutorService`).
  late TutorService _tutorService;
  late final TextEditingController _textController;
  late final ScrollController _scrollController;
  late final FocusNode _inputFocusNode;
  ConversationManager? _manager;
  bool _isInitialized = false;
  bool _showSlides = false;
  bool _isSending = false;
  bool _initError = false;
  String _initErrorMessage = '';
  String? _retryMessage;

  /// Screen-level message list that mirrors the manager history plus a
  /// streaming tutor placeholder, so replies render progressively while the
  /// LLM stream is still open (the manager only persists the assistant
  /// message after the stream ends).
  String? _initialPrompt;
  List<ConversationMessage> _displayMessages = [];
  Timer? _timer;
  Timer? _closingTimer;
  int _elapsedMinutes = 0;
  LessonPlan? _lessonPlan;
  bool _voiceOutputEnabled = false;
  bool _throttleWasActive = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController();
    _scrollController = ScrollController();
    _inputFocusNode = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initializeTutor();
    });
  }

  Future<void> _initializeTutor() async {
    if (widget.tutorService != null) {
      _tutorService = widget.tutorService!;
    } else {
      _tutorService = ref.read(tutorServiceProvider);
    }

    final studentId =
        ref.read(studentIdServiceProvider).getStudentId().data ?? '';
    final agent = ref.read(llmAgentProvider(studentId));
    _tutorService.llmAgent = agent;

    if (widget.topicId.isNotEmpty) {
      final prereqCheck = PrerequisiteCheckService();
      final prereqResult = await prereqCheck.checkPrerequisites(
        topicId: widget.topicId,
        studentId: studentId,
      );
      if (prereqResult.isSuccess &&
          !prereqResult.data!.isReady &&
          prereqResult.data!.unmetPrerequisiteTopics.isNotEmpty &&
          mounted) {
        final shouldContinue =
            await PrerequisiteCheckService.showPrerequisiteDialog(
              context,
              unmetTopics: prereqResult.data!.unmetPrerequisiteTopics,
            );
        if (!shouldContinue) {
          if (!mounted) return;
          Navigator.pop(context);
          return;
        }
      }
    }

    _startLesson();
  }

  Future<void> _startLesson() async {
    try {
      final studentId = ref.read(studentIdValueProvider);
      final l10n = AppLocalizations.of(context)!;
      final manager = await _tutorService.startLesson(
        studentId: studentId,
        subjectId: widget.subjectId,
        topicId: widget.topicId,
        topicTitle: widget.topicTitle,
        durationMinutes: widget.durationMinutes,
        scheduledSessionId: widget.scheduledSessionId,
        localeName: l10n.localeName,
      );

      _lessonPlan = manager.lessonPlan;

      _timer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsedMinutes++);
        if (_elapsedMinutes >= widget.durationMinutes && _manager != null) {
          _manager!.transitionToClosing();
          _startClosingGraceTimer();
        }
      });

      if (mounted) {
        final settings = ref.read(settingsProvider);
        setState(() {
          _manager = manager;
          _manager!.enableVoiceOutput = _voiceOutputEnabled;
          _manager!.reduceMotion =
              settings.reduceMotion || MediaQuery.disableAnimationsOf(context);
          _displayMessages = List.of(manager.messages);
          _isInitialized = true;
          _initError = false;
        });

        _sendInitialGreeting();
      }
    } catch (e) {
      _logger.w('Failed to initialize tutor conversation', e);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        setState(() {
          _initError = true;
          _initErrorMessage = l10n.tutorInitFailedGeneric;
        });
      }
    }
  }

  Future<void> _sendInitialGreeting() async {
    if (_manager == null) return;

    setState(() => _isSending = true);
    final buffer = StringBuffer();

    final l10n = AppLocalizations.of(context)!;
    final greeting = widget.scheduledSessionId != null
        ? l10n.scheduledLessonGreeting(widget.topicTitle)
        : l10n.readyToLearnAbout(widget.topicTitle);
    _initialPrompt = greeting;
    _beginStreamingExchange();
    setState(() {});
    _scrollToBottom();

    try {
      await for (final chunk in _manager!.sendMessage(greeting)) {
        if (!mounted) return;
        buffer.write(chunk);
        _updateStreamingMessage(buffer);
        setState(() {});
        _scrollToBottom();
      }
      _finishStreamingExchange();
    } catch (e) {
      _logger.w('Initial greeting failed: $e');
      _finalizeStreamingMessage();
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        setState(() {
          _initError = true;
          _initErrorMessage = l10n.tutorInitFailedGeneric;
        });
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
    _scrollToBottom();

    // If this session was launched with a pre-roll context prompt (e.g. from
    // the practice screen "Ask Tutor" button), deliver it as the first user
    // message so the tutor explains the question instead of asking the student
    // to re-describe it.
    if (mounted && widget.initialPrompt != null && _manager != null) {
      await _sendText(widget.initialPrompt!);
    }
  }

  /// Student interrupts the tutor mid-explanation
  /// (agent_must_read.md §25-30). The manager cancels the in-flight stream,
  /// keeps the partial reply, and the composer re-enables once the turn closes.
  void _stopStreaming() {
    if (!_isSending || _manager == null) return;
    _manager!.requestStop();
    ref.read(voiceServiceProvider).stopSpeaking();
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _isSending || _manager == null) return;
    _textController.clear();
    _retryMessage = null;
    await _sendText(text);
  }

  Future<void> _retryLastMessage() async {
    final text = _retryMessage;
    if (text == null || text.isEmpty || _isSending || _manager == null) return;
    _retryMessage = null;
    await _sendText(text);
  }

  Future<void> _sendText(String text) async {
    setState(() => _isSending = true);
    final buffer = StringBuffer();
    _beginStreamingExchange(studentContent: text);
    setState(() {});
    _scrollToBottom();
    try {
      await for (final chunk in _manager!.sendMessage(text)) {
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
      final errorStr = e.toString();
      final providerName = _manager!.providerName;
      String userMessage;
      if (errorStr.contains('timed out')) {
        userMessage = l10n.providerTimedOut(providerName);
      } else if (errorStr.contains('Connection refused') ||
          errorStr.contains('SocketException')) {
        userMessage = l10n.providerConnectionFailed(providerName);
      } else {
        userMessage = l10n.responseInterrupted;
      }
      await _manager!.addAssistantMessage(userMessage);
      if (!mounted) return;
      _finishStreamingExchange();
      _retryMessage = text;
      setState(() {});
      _scrollToBottom();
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
    _scrollToBottom();
    _inputFocusNode.requestFocus();
  }

  void _cancelRetryMessage() {
    setState(() {
      _retryMessage = null;
    });
  }

  ConversationMessage _studentMessage(String content) => ConversationMessage(
    id: 'student_${DateTime.now().microsecondsSinceEpoch}',
    sessionId: _manager!.sessionId,
    role: MessageRole.student,
    type: MessageType.text,
    content: content,
    timestamp: DateTime.now(),
  );

  ConversationMessage _streamingPlaceholder() => ConversationMessage(
    id: 'tutor_${DateTime.now().microsecondsSinceEpoch}',
    sessionId: _manager!.sessionId,
    role: MessageRole.tutor,
    type: MessageType.text,
    content: '',
    timestamp: DateTime.now(),
    isStreaming: true,
  );

  /// Mirrors the manager history and appends a streaming tutor placeholder so
  /// a typing indicator is visible before the first chunk arrives.
  void _beginStreamingExchange({String? studentContent}) {
    _displayMessages = [
      ..._manager!.messages,
      if (studentContent != null) _studentMessage(studentContent),
      _streamingPlaceholder(),
    ];
  }

  /// Rebuilds from the manager history (which gains the student message and
  /// any evaluation system message before the first chunk) and updates the
  /// placeholder with the accumulated stream content.
  void _updateStreamingMessage(StringBuffer buffer) {
    _displayMessages = [
      ..._manager!.messages,
      _displayMessages.last.copyWith(
        content: buffer.toString(),
        isStreaming: true,
      ),
    ];
  }

  /// The manager persisted the assistant message; replace the placeholder
  /// with the real history.
  void _finishStreamingExchange() {
    _displayMessages = List.of(_manager!.messages);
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
    if (_manager == null || _isSending) return;

    final l10n = AppLocalizations.of(context)!;
    final source = await showDialog<ImageSource>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.captureImage),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
            child: ListTile(
              leading: const Icon(Icons.camera_alt),
              title: Text(l10n.camera),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
            child: ListTile(
              leading: const Icon(Icons.photo_library),
              title: Text(l10n.gallery),
              contentPadding: EdgeInsets.zero,
            ),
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

    final bytes = await pickedFile.readAsBytes();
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
      await for (final chunk in _manager!.processImage(base64Image)) {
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
        await _manager!.addAssistantMessage(l10n.errorWithResponse);
        // The persist above can outlive the route (back → confirm
        // exit); do not touch the UI once the State is disposed.
        if (!mounted) return;
        _finishStreamingExchange();
        setState(() {});
      }
    }

    if (mounted) setState(() => _isSending = false);
    _scrollToBottom();
  }

  Future<void> _openDrawingCanvas() async {
    if (_manager == null || _isSending) return;

    final l10n = AppLocalizations.of(context)!;
    final result = await showDialog<CanvasSubmitResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _DrawingCanvasDialog(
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
        await for (final chunk in _manager!.sendMessage(result.text!)) {
          if (!mounted) return;
          buffer.write(chunk);
          _updateStreamingMessage(buffer);
          setState(() {});
          _scrollToBottom();
        }
      } else if (result.imageData != null) {
        final base64Drawing = base64Encode(result.imageData!);
        await for (final chunk in _manager!.processImage(base64Drawing)) {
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
        await _manager!.addAssistantMessage(l10n.errorWithResponse);
        // The persist above can outlive the route (back → confirm
        // exit); do not touch the UI once the State is disposed.
        if (!mounted) return;
        _finishStreamingExchange();
        setState(() {});
      }
    }

    if (mounted) setState(() => _isSending = false);
    _scrollToBottom();
  }

  void _onTranscriptionSubmitted(String text) {
    _textController.text = text;
    _sendMessage();
  }

  void _clearConversation() {
    if (_manager == null) return;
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
            onPressed: () {
              Navigator.pop(ctx);
              _manager!.clearMessages();
              _displayMessages = List.of(_manager!.messages);
              setState(() {});
            },
            child: Text(l10n.clearConversation),
          ),
        ],
      ),
    );
  }

  void _showEndLessonConfirmation() {
    if (_manager == null) return;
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
    if (_manager == null) {
      if (_initError) {
        await _tutorService.cancelActiveSession();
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
      _cancelClosingGraceTimer();
      await _tutorService.cancelActiveSession();
      _manager = null;
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (result == 'save') {
      await _endLessonInternal();
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _endLesson() async {
    await _endLessonInternal();
    if (!mounted) return;
    _showSummaryDialog();
  }

  Future<String> _endLessonInternal() async {
    if (_manager == null) return '';
    _cancelClosingGraceTimer();
    final summaryResult = await _manager!.generateSummary();
    if (summaryResult.isFailure) {
      _logger.w('Failed to generate summary: ${summaryResult.error}');
    }
    final summary = summaryResult.data ?? '';
    await _tutorService.endLesson();
    _timer?.cancel();
    return summary;
  }

  void _startClosingGraceTimer() {
    _closingTimer?.cancel();
    _closingTimer = Timer(const Duration(minutes: 3), () {
      if (!mounted || _manager == null) return;
      _logger.i('Closing grace period expired, auto-ending lesson');
      _endLessonInternal().then((_) {
        if (mounted) _showSummaryDialog();
      });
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
              _buildSummaryStats(ctx),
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

  Widget _buildSummaryStats(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final manager = _manager!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.sessionDurationMinutes(_elapsedMinutes),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _statChip(
              context,
              Icons.quiz_outlined,
              l10n.questionsCountLabel(manager.exerciseCount),
            ),
            const SizedBox(width: 8),
            _statChip(
              context,
              Icons.check_circle,
              l10n.correctCount(manager.correctCount),
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (color ?? Theme.of(context).colorScheme.primary).withValues(
          alpha: 0.1,
        ),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: AppIconSize.small,
            color: color ?? Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color ?? Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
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
    final remaining = widget.durationMinutes - _elapsedMinutes;
    final isEnding = remaining <= 0;
    final voiceController = ref.watch(voiceServiceProvider);

    return PopScope(
      canPop: !_isInitialized,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackNavigation();
      },
      child: Scaffold(
        appBar: ScreenAppBar(
          title: Text(widget.topicTitle),
          actions: [
            if (_isInitialized && _manager != null) ...[
              if (_tutorService.currentLessonBlocks != null &&
                  _tutorService.currentLessonBlocks!.isNotEmpty)
                IconButton(
                  icon: Icon(
                    _showSlides ? Icons.chat_bubble_outline : Icons.slideshow,
                  ),
                  tooltip: _showSlides ? l10n.chat : l10n.slides,
                  onPressed: () => setState(() {
                    _showSlides = !_showSlides;
                    if (_showSlides) _manager?.markSlidesUsed();
                  }),
                ),
              if (_isInitialized && _manager != null)
                IconButton(
                  icon: Icon(
                    _voiceOutputEnabled ? Icons.volume_up : Icons.volume_off,
                  ),
                  tooltip: _voiceOutputEnabled
                      ? l10n.speakerDisable
                      : l10n.speakerEnable,
                  onPressed: () {
                    setState(() {
                      _voiceOutputEnabled = !_voiceOutputEnabled;
                      _manager!.enableVoiceOutput = _voiceOutputEnabled;
                    });
                  },
                ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                tooltip: l10n.moreOptions,
                onSelected: (value) {
                  if (value == 'clear') {
                    _clearConversation();
                  } else if (value == 'end') {
                    _showEndLessonConfirmation();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'end',
                    child: ListTile(
                      leading: const Icon(Icons.stop_circle_outlined),
                      title: Text(l10n.endLesson),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'clear',
                    child: ListTile(
                      leading: const Icon(Icons.refresh),
                      title: Text(l10n.clearConversation),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ResponsiveUtils.flowMaxWidth,
            ),
            child: Column(
              children: [
                if (_isInitialized && _manager != null)
                  Column(
                    children: [
                      LessonProgressBar(
                        elapsedMinutes: _elapsedMinutes,
                        plannedDurationMinutes: widget.durationMinutes,
                        exerciseCount: _manager!.exerciseCount,
                        correctCount: _manager!.correctCount,
                        topicTitle: widget.topicTitle,
                        showTopic: false,
                        lessonPlan: _lessonPlan,
                      ),
                      _buildPhaseIndicator(),
                    ],
                  ),
                if (_initError)
                  _buildInitErrorCard(l10n)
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
                        : _buildInitLoading(l10n),
                  ),
                if (isEnding && _isInitialized && _manager != null)
                  _buildTimeEndedBanner(l10n),
                if (_retryMessage != null) _buildRetryBanner(l10n),
                if (_throttleWasActive)
                  Semantics(
                    liveRegion: true,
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
                    isEnabled: _isInitialized,
                    isLoading: _isSending,
                    hintText: ResponsiveUtils.breakpointOf(context).isXs
                        ? MediaQuery.textScalerOf(context).scale(16) > 20
                              ? l10n.tutorComposerHintCompact
                              : l10n.tutorComposerHintShort
                        : l10n.typeYourMessage,
                    sendTooltip: l10n.send,
                    onSend: _sendMessage,
                    onStop: _isSending ? _stopStreaming : null,
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VoiceBar(
                          controller: voiceController,
                          onTranscriptionSubmitted: _onTranscriptionSubmitted,
                          isEnabled: _isInitialized && !_isSending,
                          reduceMotion:
                              ref.watch(settingsProvider).reduceMotion ||
                              MediaQuery.disableAnimationsOf(context),
                        ),
                        IconButton(
                          icon: const Icon(Icons.image_outlined),
                          onPressed: _isInitialized && !_isSending
                              ? _pickImage
                              : null,
                          tooltip: l10n.captureImage,
                        ),
                        IconButton(
                          icon: const Icon(Icons.draw_outlined),
                          onPressed: _isInitialized && !_isSending
                              ? _openDrawingCanvas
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

  Widget _buildInitLoading(AppLocalizations l10n) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LoadingIndicator(),
          const SizedBox(height: 24),
          Text(
            l10n.startingLesson,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${l10n.loading}...',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 32),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
            label: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseIndicator() {
    if (_manager == null) return const SizedBox.shrink();
    final phase = _manager!.phase;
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
    return Semantics(
      label: phaseLabel,
      header: true,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ResponsiveUtils.screenPadding(context).horizontal / 2,
          vertical: 2,
        ),
        child: Row(
          children: [
            Icon(icon, size: AppIconSize.small, color: color),
            const SizedBox(width: 4),
            Text(
              phaseLabel,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInitErrorCard(AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: ResponsiveUtils.screenPadding(context),
        child: Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: AppIconSize.display,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  _initErrorMessage,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pushNamed(context, AppRoutes.apiConfig),
                      icon: const Icon(Icons.settings),
                      label: Text(l10n.goToSettings),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() {
                          _initError = false;
                          _initErrorMessage = '';
                        });
                        _initializeTutor();
                      },
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.retry),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTimeEndedBanner(AppLocalizations l10n) {
    return Semantics(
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
              color: Theme.of(context).colorScheme.error,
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
          Icon(Icons.error_outline, size: AppIconSize.inline, color: cs.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.messageFailedRetry,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onErrorContainer),
            ),
          ),
          TextButton.icon(
            onPressed: _retryLastMessage,
            icon: const Icon(Icons.refresh, size: AppIconSize.inline),
            label: Text(l10n.retry),
          ),
          TextButton.icon(
            onPressed: _cancelRetryMessage,
            icon: const Icon(Icons.close, size: AppIconSize.inline),
            label: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }

  Future<void> _submitMessageFeedback(
    ConversationMessage message,
    FeedbackSentiment sentiment,
  ) async {
    final manager = _manager;
    if (manager == null || message.id.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    try {
      final repo = ref.read(lessonFeedbackRepositoryProvider);
      final result = await repo.submitFeedback(
        studentId: manager.studentId,
        targetType: 'explanation',
        messageId: message.id,
        sentiment: sentiment.name,
      );
      if (result.isFailure && mounted && l10n != null) {
        _logger.w('Failed to submit message feedback: ${result.error}');
      } else if (mounted && l10n != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.feedbackThanks),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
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
      return Center(child: Text(l10n.startingLesson));
    }

    return Align(
      alignment: Alignment.bottomCenter,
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
            onThumbsUp: isTutor && !msg.isStreaming
                ? () => _submitMessageFeedback(msg, FeedbackSentiment.positive)
                : null,
            onThumbsDown: isTutor && !msg.isStreaming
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

  Widget _buildSlidesView() {
    final blocks = _lessonBlocks;
    return SlidesPresentationWidget(blocks: blocks);
  }
}

class CanvasSubmitResult {
  final Uint8List? imageData;
  final String? text;
  final bool isText;

  const CanvasSubmitResult({this.imageData, this.text, this.isText = false});
}

class _DrawingCanvasDialog extends StatefulWidget {
  final AppLocalizations l10n;
  final bool largeTouchTargets;

  const _DrawingCanvasDialog({
    required this.l10n,
    required this.largeTouchTargets,
  });

  @override
  State<_DrawingCanvasDialog> createState() => _DrawingCanvasDialogState();
}

class _DrawingCanvasDialogState extends State<_DrawingCanvasDialog> {
  CanvasInputMode _inputMode = CanvasInputMode.draw;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.l10n.drawingCanvas,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: CanvasDrawingWidget(
                  onDrawingComplete: (data) {
                    Navigator.pop(context, CanvasSubmitResult(imageData: data));
                  },
                  onTextRecognized: (text) {
                    Navigator.pop(
                      context,
                      CanvasSubmitResult(text: text, isText: true),
                    );
                  },
                  inputMode: _inputMode,
                  onInputModeChanged: (mode) {
                    setState(() {
                      _inputMode = mode;
                    });
                  },
                  largeTouchTargets: widget.largeTouchTargets,
                  showTools: true,
                  showColorPicker: true,
                  showStrokeWidth: true,
                  showInputModeSelector: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
