import 'dart:async';

import 'package:flutter/material.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider;
import 'package:studyking/core/constants/app_constants.dart' show defaultModelForProvider, Timeouts;
import 'package:studyking/core/providers/app_providers.dart' show llmProviderProvider, selectedModelProvider, settingsProvider;
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/quickguide/presentation/widgets/mode_navigation_widget.dart';
import 'package:studyking/features/quickguide/presentation/widgets/message_list_widget.dart';
import 'package:studyking/features/quickguide/presentation/widgets/suggested_prompts_widget.dart';
import 'package:studyking/features/quickguide/presentation/widgets/help_dialog.dart';

class QuickGuideScreen extends ConsumerStatefulWidget {
  final LlmService? llmService;
  final String defaultModelId;
  final String? systemPrompt;
  final bool showModeNavigation;

  const QuickGuideScreen({
    super.key,
    this.llmService,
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

  ConversationMemory _getMemory() {
    if (_memory != null) return _memory!;
    final llm = _getLlmService();
    _memory = ConversationMemory(
      sessionId: 'quickguide',
      summarizer: (messages) => _summarizeMessages(messages, llm),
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
  }

  LlmService _getLlmService() {
    if (widget.llmService != null) return widget.llmService!;
    return ref.read(llmServiceProvider);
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
    try {
      final llm = _getLlmService();
      if (llm.config.needsApiKey) {
        await _showNoApiKeyMessage(l10n);
        if (mounted) {
          final idx = _messages.length - 1;
          setState(() {
            _messages[idx] = _messages[idx].copyWith(isStreaming: false);
            _isStreaming = false;
          });
        }
        return;
      }

      final effectiveSystem = widget.systemPrompt ?? '${l10n.quickGuideSystemPrompt}\n$studyVisualGuide';
      final savedModel = ref.read(selectedModelProvider);
      final provider = ref.read(llmProviderProvider);
      final effectiveModelId = savedModel.isNotEmpty
          ? savedModel
          : (widget.defaultModelId.isNotEmpty
              ? widget.defaultModelId
              : defaultModelForProvider(provider));

      await for (final chunk in llm.chatStream(
        message: text,
        modelId: effectiveModelId,
        memory: _getMemory(),
        systemPrompt: effectiveSystem,
        feature: 'tutor_quick_guide',
      )) {
        buffer.write(chunk);
        if (mounted) {
          final idx = _messages.length - 1;
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              content: buffer.toString(),
              isStreaming: true,
            );
          });
        }
        _scrollToBottom();
      }
    } catch (e) {
      _logger.w('QuickGuide error', e);
      buffer.write(_fallbackResponse(text, l10n));
    }

    if (mounted) {
      final idx = _messages.length - 1;
      setState(() {
        _messages[idx] = _messages[idx].copyWith(
          content: buffer.toString(),
          isStreaming: false,
          tokenCount: buffer.length ~/ 4,
        );
        _isStreaming = false;
      });
    }
    // Persist the user turn now that the stream is done, immediately
    // before the assistant reply, so the next turn's history reads
    // user -> assistant in order and the just-sent message was sent
    // exactly once (as the `message` argument) (#2760). The no-key
    // early return above never reaches here, so no unanswered user
    // turn is left dangling in memory.
    final memResult = await _getMemory().addUserMessage(text);
    if (memResult.isFailure) _logger.w('Failed to persist quick guide message: ${memResult.error}');
    await _getMemory().addAssistantMessage(buffer.toString());
    _scrollToBottom();
  }

  String _fallbackResponse(String text, AppLocalizations l10n) {
    final lower = text.normalized;
    if (lower.contains('explain')) return l10n.fallbackExplainResponse;
    if (lower.contains('quiz') || lower.contains('question')) return l10n.fallbackQuizResponse;
    if (lower.contains('math') || lower.contains('calculate')) return l10n.fallbackMathResponse;
    return l10n.fallbackGeneralResponse;
  }

  static Future<String?> _summarizeMessages(
    List<ConversationMessage> messages,
    LlmService llmService,
  ) async {
    final convMaps = ConversationMemory.fromConversationMessages(messages);
    if (convMaps.isEmpty) return null;

    final messagesStr = convMaps
        .map((m) => '[${m['role']}]: ${m['content']}')
        .join('\n');

    final result = await llmService.chat(
      message: 'Summarise the key points from this conversation. '
          'Be concise: list topics, questions, and decisions made.\n\n'
          '$messagesStr',
      modelId: '',
      systemPrompt: 'You compress conversation history into a short summary '
          'that preserves context for an AI tutor. Output 1-3 sentences.',
      feature: 'conversation_memory_compression',
    );

    if (result.isFailure) return null;
    return result.data;
  }

  Future<void> _showNoApiKeyMessage(AppLocalizations l10n) async {
    final idx = _messages.length - 1;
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
    return position.maxScrollExtent - position.pixels < _autoScrollNearBottomThreshold;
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
        _userScrolledUp =
            distanceToBottom >= _autoScrollNearBottomThreshold;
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
      unawaited(scrollFuture.whenComplete(() {
        if (generation == _autoScrollGeneration) {
          _autoScrollInFlight = false;
        }
      }));
    });
  }

  void _selectPrompt(String prompt) {
    _textController.text = prompt;
    _sendMessage();
  }

  void _clearConversation() {
    setState(() {
      final l10n = AppLocalizations.of(context)!;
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
      _showSuggestions = true;
      _hasInteracted = false;
    });
    _memory?.clear();
  }

  @override
  void dispose() {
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
        title: Text(l10n.quickGuide),
        actions: [
          if (_hasInteracted)
            Semantics(
              label: l10n.clearConversation,
              button: true,
              child: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: l10n.clearConversation,
                onPressed: _clearConversation,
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
        child: Center(child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: ResponsiveUtils.formMaxWidth + ResponsiveUtils.screenPadding(context).horizontal),
          child: Column(
          children: [
            if (_getLlmService().config.needsApiKey)
              _buildApiKeyBanner(l10n, theme),
            if (_showSuggestions && !_hasInteracted && widget.showModeNavigation)
              const ModeNavigationWidget(),
            Expanded(
              child: _messages.isEmpty
                  ? _buildEmptyState(l10n)
                  : NotificationListener<ScrollNotification>(
                      onNotification: _handleScrollNotification,
                      child: MessageListWidget(
                        messages: _messages,
                        scrollController: _scrollController,
                        reduceMotion: reduceMotion,
                      ),
                    ),
            ),
            if (_showSuggestions && !_hasInteracted)
              Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 8,
                ),
                child: SuggestedPromptsWidget(
                  prompts: _suggestedPrompts,
                  onSelectPrompt: _selectPrompt,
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
              semanticsLabel: l10n.semanticsMessageInput,
              semanticsHint: l10n.messageInputHint,
            ),
          ],
        ))),
      ),
    );
  }

  Widget _buildEmptyState(AppLocalizations l10n) {
    return EmptyStateWidget(
      icon: Icons.auto_awesome,
      title: l10n.quickGuide,
      subtitle: l10n.askAnything,
    );
  }

  Widget _buildApiKeyBanner(AppLocalizations l10n, ThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: theme.colorScheme.errorContainer.withValues(alpha: 0.3),
      child: Row(
        children: [
          Icon(Icons.key, color: theme.colorScheme.error, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.apiKeyRequired,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => Navigator.pushNamed(context, AppRoutes.apiConfig),
            child: Text(l10n.configureNow, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
