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
    // Resolved here (synchronously, before any await) and captured by the
    // summarizer: the summarizer runs asynchronously inside
    // ConversationMemory, where reading `ref` could outlive this State.
    final modelId = _resolveModelId();
    _memory = ConversationMemory(
      sessionId: 'quickguide',
      summarizer: (messages) =>
          _summarizeMessages(messages, llm, modelId: modelId),
    );
    return _memory!;
  }

  /// The model every Quick Guide LLM call must use: the saved selection,
  /// then the screen's default, then the provider default. An empty id is
  /// rejected by [LlmService] before any provider is called (#2014).
  String _resolveModelId() {
    final savedModel = ref.read(selectedModelProvider);
    if (savedModel.isNotEmpty) return savedModel;
    if (widget.defaultModelId.isNotEmpty) return widget.defaultModelId;
    return defaultModelForProvider(ref.read(llmProviderProvider));
  }

  List<ConversationMessage> _messages = [];
  List<String> _suggestedPrompts = [];
  String? _initializedLocaleName;
  bool _isStreaming = false;
  bool _hasInteracted = false;
  bool _showSuggestions = true;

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

    { final memResult = await _getMemory().addUserMessage(text); if (memResult.isFailure) _logger.w('Failed to persist quick guide message: ${memResult.error}'); }
    if (!mounted) return;
    _scrollToBottom();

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
      if (llm.config.apiKey.isEmpty) {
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

      final effectiveSystem = widget.systemPrompt ?? '${l10n.quickGuideSystemPrompt}\n$studyVisualGuide';
      final effectiveModelId = _resolveModelId();

      await for (final chunk in llm.chatStream(
        message: text,
        modelId: effectiveModelId,
        memory: _getMemory(),
        systemPrompt: effectiveSystem,
        feature: 'tutor_quick_guide',
      )) {
        buffer.write(chunk);
        if (!mounted) break;
        final idx = _indexOfMessage(tutorMessageId);
        if (idx < 0) {
          // The tutor placeholder is gone (e.g. the conversation was
          // cleared): never write by last-index onto the welcome
          // message, and never persist this stale streamed answer.
          _logger.w('QuickGuide tutor message cleared during stream; dropping chunk');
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
    } catch (e) {
      _logger.w('QuickGuide error', e);
      // Keep the partial answer instead of silently concatenating the
      // canned fallback onto it; only use the fallback when nothing
      // arrived (#2528).
      if (buffer.isEmpty) {
        buffer.write(_fallbackResponse(text, l10n));
      } else {
        buffer.write('\n\n${l10n.responseInterrupted}');
      }
    }

    var persisted = false;
    if (mounted) {
      final idx = _indexOfMessage(tutorMessageId);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            content: buffer.toString(),
            isStreaming: false,
            tokenCount: buffer.length ~/ 4,
          );
          _isStreaming = false;
        });
        persisted = true;
      } else {
        // Cleared mid-stream: do not resurrect the answer in the UI
        // or prime the freshly cleared memory with it.
        _logger.w('QuickGuide tutor message cleared during stream; not persisting streamed answer');
        setState(() => _isStreaming = false);
      }
    }
    if (persisted) {
      await _getMemory().addAssistantMessage(buffer.toString());
    }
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
    LlmService llmService, {
    required String modelId,
  }) async {
    final convMaps = ConversationMemory.fromConversationMessages(messages);
    if (convMaps.isEmpty) return null;

    final messagesStr = convMaps
        .map((m) => '[${m['role']}]: ${m['content']}')
        .join('\n');

    final result = await llmService.chat(
      message: 'Summarise the key points from this conversation. '
          'Be concise: list topics, questions, and decisions made.\n\n'
          '$messagesStr',
      modelId: modelId,
      systemPrompt: 'You compress conversation history into a short summary '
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
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        final reduceMotion = ref.read(settingsProvider).reduceMotion;
        if (reduceMotion) {
          _scrollController.jumpTo(
            _scrollController.position.maxScrollExtent,
          );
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

  void _selectPrompt(String prompt) {
    _textController.text = prompt;
    _sendMessage();
  }

  void _clearConversation() {
    // Defence in depth alongside the disabled button: clearing
    // mid-stream would let the in-flight loop overwrite the welcome
    // message and re-prime the just-cleared memory.
    if (_isStreaming) return;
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
        child: Center(child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: ResponsiveUtils.formMaxWidth + ResponsiveUtils.screenPadding(context).horizontal),
          child: Column(
          children: [
            // Everything above the input scrolls with the message list:
            // on short viewports (landscape phone, 2x text scale) the
            // fixed children used to overflow the Column (#1613).
            Expanded(
              child: _messages.isEmpty
                  ? _buildEmptyState(l10n)
                  : MessageListWidget(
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

  /// API-key banner and mode navigation, rendered as the message list
  /// header so they scroll (and can be scrolled past) instead of taking
  /// fixed height from the Column.
  Widget? _buildScrollableHeader(AppLocalizations l10n, ThemeData theme) {
    final showBanner = _getLlmService().config.apiKey.isEmpty;
    final showModeNav =
        _showSuggestions && !_hasInteracted && widget.showModeNavigation;
    if (!showBanner && !showModeNav) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showBanner) _buildApiKeyBanner(l10n, theme),
        if (showModeNav) const ModeNavigationWidget(),
      ],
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
