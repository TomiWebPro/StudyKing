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

  ConversationMemory _getMemory() {
    final injected = widget.memory;
    if (injected != null) return injected;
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
      await _persistAssistantReply(buffer.toString(), l10n);
    }
    _scrollToBottom();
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
      // Same shared reset as the locale-change path: rebuild the
      // greeting AND the prompts in the current locale (#1614).
      _resetPristineContent(AppLocalizations.of(context)!);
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
            if (_getLlmService().config.apiKey.isEmpty)
              _buildApiKeyBanner(l10n, theme),
            if (_showSuggestions && !_hasInteracted && widget.showModeNavigation)
              const ModeNavigationWidget(),
            Expanded(
              child: _messages.isEmpty
                  ? _buildEmptyState(l10n)
                  : MessageListWidget(
                      messages: _messages,
                      scrollController: _scrollController,
                      reduceMotion: reduceMotion,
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
