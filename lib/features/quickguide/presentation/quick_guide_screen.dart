// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider;
import 'package:studyking/core/constants/app_constants.dart'
    show defaultModelForProvider, Timeouts;
import 'package:studyking/core/providers/app_providers.dart'
    show llmProviderProvider, selectedModelProvider, settingsProvider;
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/quickguide/presentation/widgets/mode_navigation_widget.dart';
import 'package:studyking/features/quickguide/presentation/widgets/message_list_widget.dart';
import 'package:studyking/features/quickguide/presentation/widgets/suggested_prompts_widget.dart';
import 'package:studyking/features/quickguide/presentation/widgets/help_dialog.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

class QuickGuideScreen extends ConsumerStatefulWidget {
  final LlmService? llmService;

  /// Optional conversation memory (tests and embedders). When omitted a
  /// summarizer-backed memory is created lazily from [llmService].
  final ConversationMemory? memory;
  final String defaultModelId;
  final String? systemPrompt;
  final bool showModeNavigation;

  const QuickGuideScreen({
    super.key,
    this.llmService,
    this.memory,
    this.defaultModelId = '',
    this.systemPrompt,
    this.showModeNavigation = true,
  });

  @override
  ConsumerState<QuickGuideScreen> createState() => _QuickGuideScreenState();
}

class _QuickGuideScreenState extends ConsumerState<QuickGuideScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();
  final Uuid _uuid = const Uuid();
  static final Logger _logger = const Logger('QuickGuide');
  ConversationMemory? _memory;
  StreamIterator<LlmStreamEvent>? _streamIterator;

  ConversationMemory _getMemory() {
    final injected = widget.memory;
    if (injected != null) return injected;
    if (_memory != null) return _memory!;
    _memory = ConversationMemory(
      sessionId: 'quickguide',
      truncationNotice: AppLocalizations.of(context)?.conversationHistoryTrimmed,
      // Resolve the service at summarization time, not when the memory is
      // first created: llmServiceProvider rebuilds when the API key, base
      // URL, provider or model changes, and the chat stream already picks
      // up the new instance. Capturing the first one here would keep
      // history compression on a stale configuration forever (#2382).
      // The model id comes from that same live instance so the summarizer
      // never calls chat() with an empty model id (#420).
      summarizer: (messages) {
        final llm = _getLlmService();
        return _summarizeMessages(messages, llm, _effectiveModelId(llm));
      },
    );
    return _memory!;
  }

  List<ConversationMessage> _messages = [];
  List<String> _suggestedPrompts = [];
  String? _initializedLocaleName;
  bool _isStreaming = false;
  bool _hasInteracted = false;
  bool _showSuggestions = true;
  bool _userScrolledUp = false;
  bool _autoScrollInFlight = false;
  int _autoScrollGeneration = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = AppLocalizations.of(context)!;
    // The State survives tab switches (per-tab Navigators), so the
    // pristine greeting and prompts must be re-resolved when the
    // locale changes (i18n Locale Switching Gotcha). Only the
    // pre-interaction content is touched — an in-progress
    // conversation keeps the user's messages.
    final localeChanged =
        _initializedLocaleName != null &&
        _initializedLocaleName != l10n.localeName;
    if (_messages.isEmpty || (localeChanged && !_hasInteracted)) {
      _resetPristineContent(l10n);
    }
  }

  /// Rebuilds the pristine greeting and suggested prompts together with
  /// the locale they were resolved for. Every regeneration site (locale
  /// change and Clear) must go through this so no cached l10n content is
  /// left behind in the previous locale (i18n Locale Switching Gotcha).
  void _resetPristineContent(AppLocalizations l10n) {
    _initializedLocaleName = l10n.localeName;
    _messages = [
      ConversationMessage(
        id: _uuid.v4(),
        sessionId: 'quickguide',
        role: MessageRole.tutor,
        type: MessageType.text,
        content: l10n.quickGuideWelcomeMessage,
        timestamp: DateTime.now(),
      ),
    ];
    _suggestedPrompts = [
      l10n.suggestedPromptExplain,
      l10n.suggestedPromptQuiz,
      l10n.suggestedPromptMath,
    ];
  }

  LlmService _getLlmService() {
    if (widget.llmService != null) return widget.llmService!;
    return ref.read(llmServiceProvider);
  }

  /// The one capability decision from [LlmConfiguration]: keyless local
  /// providers (Ollama) are usable without an API key, cloud providers are
  /// not (#419).
  bool get _canUseProvider => _getLlmService().config.canUseProvider;

  /// Model id shared by the chat turn and the memory summarizer so the
  /// summarizer never calls [LlmService.chat] with an empty model id (#420).
  String _effectiveModelId(LlmService llm) {
    final savedModel = ref.read(selectedModelProvider);
    if (savedModel.isNotEmpty) return savedModel;
    if (widget.defaultModelId.isNotEmpty) return widget.defaultModelId;
    final providerDefault = defaultModelForProvider(
      ref.read(llmProviderProvider),
    );
    return providerDefault.isNotEmpty ? providerDefault : llm.config.model;
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _isStreaming) return;

    // Resolved before the first await so post-await paths (including the
    // catch block after the LLM stream) never read `context` once the
    // screen may have been popped (i18n Locale Switching Gotcha).
    final l10n = AppLocalizations.of(context)!;

    setState(() {
      _hasInteracted = true;
      _showSuggestions = false;
    });

    final userMessage = ConversationMessage(
      id: _uuid.v4(),
      sessionId: 'quickguide',
      role: MessageRole.student,
      type: MessageType.text,
      content: text,
      timestamp: DateTime.now(),
    );

    _textController.clear();
    _inputFocusNode.unfocus();

    setState(() {
      _messages.add(userMessage);
      _isStreaming = true;
    });

    // The user turn is persisted to memory only after the stream
    // completes (see below): LlmService._buildMessages appends the
    // `message` argument after the full memory history, so adding it
    // before the call would send the same user turn twice (#2760).
    if (!mounted) return;
    _scrollToBottom(force: true);

    final tutorMessageId = _uuid.v4();
    final placeholder = ConversationMessage(
      id: tutorMessageId,
      sessionId: 'quickguide',
      role: MessageRole.tutor,
      type: MessageType.text,
      content: '',
      timestamp: DateTime.now(),
      isStreaming: true,
    );
    setState(() => _messages.add(placeholder));

    final buffer = StringBuffer();
    // What the model itself said, when the stream broke off.
    String? interruptedAnswer;
    try {
      final llm = _getLlmService();
      if (!_canUseProvider) {
        await _showNoApiKeyMessage(l10n, tutorMessageId);
        if (mounted) {
          final idx = _indexOfMessage(tutorMessageId);
          if (idx >= 0) {
            setState(() {
              _messages[idx] = _messages[idx].copyWith(isStreaming: false);
              _isStreaming = false;
            });
          } else {
            setState(() => _isStreaming = false);
          }
        }
        return;
      }

      final effectiveSystem =
          widget.systemPrompt ??
          '${l10n.quickGuideSystemPrompt}\n$studyVisualGuide';
      final effectiveModelId = _effectiveModelId(llm);

      // The current user turn is only passed as `message` (and added to
      // the memory after the stream), so the composed request never
      // contains it twice (#421). The iterator is kept on the State so
      // dispose() and the stop action can cancel the in-flight stream
      // (#613).
      final iterator = StreamIterator<LlmStreamEvent>(
        llm.chatStreamEvents(
          message: text,
          modelId: effectiveModelId,
          memory: _getMemory(),
          systemPrompt: effectiveSystem,
          feature: 'tutor_quick_guide',
          localeName: l10n.localeName,
        ),
      );
      _streamIterator = iterator;
      String? setupMessage;
      try {
        while (await iterator.moveNext()) {
          final event = iterator.current;
          if (event is LlmStreamSetupError) {
            // Typed setup failure: localize it at this UI boundary and
            // never persist the notice as an assistant answer (#1904).
            setupMessage = event.issue.localizedMessage(l10n);
            break;
          }
          if (event is LlmStreamLocaleError) {
            setupMessage = l10n.somethingWentWrong;
            break;
          }
          if (event is! LlmStreamContent) continue;
          final chunk = event.text;
          buffer.write(chunk);
          if (!mounted) break;
          final idx = _indexOfMessage(tutorMessageId);
          if (idx < 0) {
            // The tutor placeholder is gone (e.g. the conversation was
            // cleared): never write by last-index onto the welcome
            // message, and never persist this stale streamed answer.
            _logger.w(
              'QuickGuide tutor message cleared during stream; dropping chunk',
            );
            break;
          }
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              content: buffer.toString(),
              isStreaming: true,
            );
          });
          _scrollToBottom();
        }
      } finally {
        if (identical(_streamIterator, iterator)) _streamIterator = null;
        _cancelStreamIterator(iterator);
      }
      final failedSetup = setupMessage;
      if (failedSetup != null) {
        if (mounted) {
          final idx = _indexOfMessage(tutorMessageId);
          if (idx >= 0) {
            setState(() {
              _messages[idx] = _messages[idx].copyWith(
                content: failedSetup,
                isStreaming: false,
              );
              _isStreaming = false;
            });
          } else {
            setState(() => _isStreaming = false);
          }
        }
        return;
      }
    } catch (e) {
      _logger.w('QuickGuide error', e);
      interruptedAnswer = buffer.toString();
      _appendStreamError(buffer, l10n);
    }

    var persisted = false;
    if (mounted) {
      final idx = _indexOfMessage(tutorMessageId);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            content: buffer.toString(),
            isStreaming: false,
            tokenCount: TokenEstimator.estimateText(buffer.toString()),
          );
          _isStreaming = false;
        });
        persisted = true;
      } else {
        // Cleared mid-stream: do not resurrect the answer in the UI
        // or prime the freshly cleared memory with it.
        _logger.w(
          'QuickGuide tutor message cleared during stream; not persisting streamed answer',
        );
        setState(() => _isStreaming = false);
      }
    }
    if (persisted) {
      final userResult = await _getMemory().addUserMessage(text);
      if (userResult.isFailure) {
        _logger.w('Failed to persist quick guide message: ${userResult.error}');
      }
      // The fallback text and the interruption note are interface text,
      // not tutor turns (#614).
      final answer = interruptedAnswer ?? buffer.toString();
      if (answer.isNotEmpty) {
        await _persistAssistantReply(answer, l10n);
      }
    }

    _scrollToBottom();
  }

  /// Appends the failure outcome for a stream that already produced
  /// [buffer]: keep the partial answer instead of silently concatenating the
  /// canned fallback onto it; only use the fallback when nothing arrived
  /// (#2528).
  void _appendStreamError(StringBuffer buffer, AppLocalizations l10n) {
    if (buffer.isEmpty) {
      // One localized general fallback: intent is never guessed from
      // keywords in the user text (#2015).
      buffer.write(l10n.fallbackGeneralResponse);
    } else {
      buffer.write('\n\n${l10n.responseInterrupted}');
    }
  }

  /// Persists the assistant reply and surfaces a failed write. A log line
  /// alone would leave the user reading a reply the assistant never
  /// remembers, so a failure also shows a visible degraded-state notice
  /// (#1615, architect Direction). The add is not retried as a whole:
  /// [ConversationMemory.addMessage] records the turn in memory before
  /// persisting it, so a retry would duplicate the turn in the session.
  Future<void> _persistAssistantReply(
    String reply,
    AppLocalizations l10n,
  ) async {
    final result = await _getMemory().addAssistantMessage(reply);
    if (result.isFailure) {
      _logger.w('Failed to persist assistant reply: ${result.error}');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.quickGuideReplyNotSaved)),
      );
    }
  }

  static Future<String?> _summarizeMessages(
    List<ConversationMessage> messages,
    LlmService llmService,
    String modelId,
  ) async {
    final convMaps = ConversationMemory.fromConversationMessages(messages);
    if (convMaps.isEmpty) return null;

    final messagesStr = convMaps
        .map((m) => '[${m['role']}]: ${m['content']}')
        .join('\n');

    final result = await llmService.chat(
      message:
          'Summarise the key points from this conversation. '
          'Be concise: list topics, questions, and decisions made.\n\n'
          '$messagesStr',
      modelId: modelId,
      systemPrompt:
          'You compress conversation history into a short summary '
          'that preserves context for an AI tutor. Output 1-3 sentences.',
      feature: 'conversation_memory_compression',
    );

    if (result.isFailure) {
      // Without this log the compression failure is invisible and the
      // memory silently degrades to dropping the oldest messages.
      _logger.w('Conversation summarization failed: ${result.error}');
      return null;
    }
    return result.data;
  }

  int _indexOfMessage(String id) =>
      _messages.indexWhere((message) => message.id == id);

  Future<void> _showNoApiKeyMessage(
    AppLocalizations l10n,
    String tutorMessageId,
  ) async {
    final idx = _indexOfMessage(tutorMessageId);
    if (idx < 0) return;
    if (mounted) {
      setState(() {
        _messages[idx] = _messages[idx].copyWith(
          content: l10n.apiKeyNeeded,
          isStreaming: false,
        );
      });
    }
    final configureMsg = ConversationMessage(
      id: _uuid.v4(),
      sessionId: 'quickguide',
      role: MessageRole.tutor,
      type: MessageType.text,
      content: l10n.pleaseConfigureApiKey,
      timestamp: DateTime.now(),
    );
    setState(() => _messages.add(configureMsg));
    _scrollToBottom(force: true);
  }

  /// How close to the bottom (in logical pixels) the transcript must be
  /// for streaming updates to keep auto-scrolling (#2685).
  static const double _autoScrollNearBottomThreshold = 48;

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.maxScrollExtent - position.pixels <
        _autoScrollNearBottomThreshold;
  }

  /// Tracks whether the reader has scrolled away from the bottom.
  /// User drags always update the flag; other scroll updates (wheel,
  /// fling settling) update it too, except while one of our own
  /// auto-scroll animations is in flight — those updates merely lag
  /// behind the growing extent and must not trip the gate (#2685).
  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      final distanceToBottom = metrics.maxScrollExtent - metrics.pixels;
      if (notification.dragDetails != null || !_autoScrollInFlight) {
        _userScrolledUp = distanceToBottom >= _autoScrollNearBottomThreshold;
      }
    }
    return false;
  }

  /// Scrolls the transcript to the bottom unless the reader has
  /// scrolled up to re-read earlier messages. A chunk arriving while
  /// the previous auto-scroll animation is still in flight counts as
  /// "at the bottom": the pixels legitimately lag the extent then.
  /// [force] is used for the reader's own send, whose new exchange
  /// should always scroll into view (and clears the scrolled-up flag).
  void _scrollToBottom({bool force = false}) {
    if (force) _userScrolledUp = false;
    if (!force &&
        (_userScrolledUp || !(_isNearBottom || _autoScrollInFlight))) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The callback can outlive the State (stream finalisation after a
      // pop); never touch the disposed controller/ref in that case (#613).
      if (!mounted) return;
      if (!_scrollController.hasClients) return;
      if (!force && _userScrolledUp) return;
      final reduceMotion = ref.read(settingsProvider).reduceMotion;
      final target = _scrollController.position.maxScrollExtent;
      final Future<void> scrollFuture;
      if (reduceMotion) {
        _scrollController.jumpTo(target);
        scrollFuture = Future<void>.value();
      } else {
        scrollFuture = _scrollController.animateTo(
          target,
          duration: Timeouts.ms100,
          curve: Curves.easeOut,
        );
      }
      _autoScrollInFlight = true;
      final generation = ++_autoScrollGeneration;
      unawaited(
        scrollFuture.whenComplete(() {
          if (generation == _autoScrollGeneration) {
            _autoScrollInFlight = false;
          }
        }),
      );
    });
  }

  void _selectPrompt(String prompt) {
    _textController.text = prompt;
    _sendMessage();
  }

  /// Cancel the active stream turn. A provider stream may surface an
  /// error after its subscription was cancelled (e.g. a delayed
  /// connection drop); nobody is listening any more, so it is logged
  /// here instead of becoming an unhandled async error (#613).
  void _cancelStreamIterator(StreamIterator<LlmStreamEvent> iterator) {
    unawaited(
      iterator.cancel().catchError((Object error) {
        _logger.w('QuickGuide stream error after cancellation', error);
      }),
    );
  }

  /// Cancel the visible stream; the send loop finalises the partial
  /// answer and re-enables the input once cancellation completes (#613).
  void _stopStreaming() {
    final iterator = _streamIterator;
    if (iterator == null) return;
    _cancelStreamIterator(iterator);
  }

  void _clearConversation() {
    // Defence in depth alongside the disabled button: clearing
    // mid-stream would let the in-flight loop overwrite the welcome
    // message and re-prime the just-cleared memory.
    if (_isStreaming) return;
    setState(() {
      // Same shared reset as the locale-change path: rebuild the
      // greeting AND the prompts in the current locale (#1614).
      _resetPristineContent(AppLocalizations.of(context)!);
      _showSuggestions = true;
      _hasInteracted = false;
    });
    // An injected memory is the one actually in use and can only be cleared.
    // The screen's own instance is dropped instead: an in-flight compression
    // from the previous answer can still insert its summary after a clear,
    // re-priming the freshly reset conversation. The next send gets a
    // brand-new memory (#1367).
    widget.memory?.clear();
    _memory = null;
  }

  @override
  void dispose() {
    final iterator = _streamIterator;
    if (iterator != null) {
      // Stop pulling chunks and billing tokens for a screen that is gone.
      _cancelStreamIterator(iterator);
    }
    _textController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reduceMotion = ref.watch(settingsProvider).reduceMotion;

    return Scaffold(
      appBar: AppBar(
        title: N77Head(l10n.quickGuide),
        actions: [
          if (_hasInteracted)
            Semantics(
              label: l10n.clearConversation,
              button: true,
              child: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: l10n.clearConversation,
                onPressed: _isStreaming ? null : _clearConversation,
              ),
            ),
          Semantics(
            label: l10n.quickGuideHelp,
            button: true,
            child: IconButton(
              icon: const Icon(Icons.help_outline),
              tooltip: l10n.help,
              onPressed: () => showQuickGuideHelpDialog(context),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth:
                  ResponsiveUtils.formMaxWidth +
                  ResponsiveUtils.screenPadding(context).horizontal,
            ),
            child: Column(
              children: [
                // Everything above the input scrolls with the message list:
                // on short viewports (landscape phone, 2x text scale) the
                // fixed children used to overflow the Column (#1613).
                Expanded(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleScrollNotification,
                    child: MessageListWidget(
                      messages: _messages,
                      scrollController: _scrollController,
                      reduceMotion: reduceMotion,
                      header: _buildScrollableHeader(l10n, theme),
                      footer: _showSuggestions && !_hasInteracted
                          ? Padding(
                              padding: EdgeInsets.only(
                                bottom:
                                    MediaQuery.paddingOf(context).bottom + 8,
                              ),
                              child: SuggestedPromptsWidget(
                                prompts: _suggestedPrompts,
                                onSelectPrompt: _selectPrompt,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
                ConversationInput(
                  controller: _textController,
                  focusNode: _inputFocusNode,
                  isEnabled: true,
                  isLoading: _isStreaming,
                  hintText: l10n.askAnything,
                  sendTooltip: l10n.sendMessage,
                  onSend: _sendMessage,
                  onStop: _isStreaming ? _stopStreaming : null,
                  semanticsLabel: l10n.semanticsMessageInput,
                  semanticsHint: l10n.messageInputHint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// API-key banner and mode navigation, rendered as the message list
  /// header so they scroll (and can be scrolled past) instead of taking
  /// fixed height from the Column.
  Widget? _buildScrollableHeader(AppLocalizations l10n, ThemeData theme) {
    final showBanner = !_canUseProvider;
    final showModeNav =
        _showSuggestions && !_hasInteracted && widget.showModeNavigation;
    if (!showBanner && !showModeNav) return null;
    // The mode-navigation leaf widget is pure presentation; this screen
    // (the quick-guide composition root, already allowlisted for its
    // cross-feature wiring) resolves the subject context it needs.
    final primarySubject = showModeNav
        ? (ref.watch(subjectListProvider).valueOrNull ?? const <Subject>[])
              .firstOrNull
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showBanner) _buildApiKeyBanner(l10n, theme),
        if (showModeNav)
          ModeNavigationWidget(
            primarySubject: primarySubject,
            loadTutorTopic: _loadTutorTopic,
          ),
      ],
    );
  }

  /// The first topic belonging to [subject], or null when the subject has
  /// no topic or the topic read failed (logged, never masked as empty).
  Future<Topic?> _loadTutorTopic(Subject subject) async {
    final result = await ref.read(topicRepositoryProvider).getAll();
    return result.when(
      success: (topics) => topics
          .where(
            (t) => t.subjectId == subject.id || subject.topicIds.contains(t.id),
          )
          .firstOrNull,
      failure: (error) {
        _logger.w('Failed to load topics for AI Tutor', error);
        return null;
      },
    );
  }

  Widget _buildApiKeyBanner(AppLocalizations l10n, ThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: theme.colorScheme.errorContainer.withValues(alpha: 0.3),
      // Wrap, not Row: at 2x text scale the "configure" button alone is
      // wider than a phone viewport, so it must be able to move to its
      // own run instead of overflowing (#1613).
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Icon(Icons.key, color: theme.colorScheme.error, size: 20),
          Text(
            l10n.apiKeyRequired,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () => Navigator.pushNamed(context, AppRoutes.apiConfig),
            child: Text(
              l10n.configureNow,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
