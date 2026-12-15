import 'package:studyking/core/constants/llm_defaults.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Agent tool that switches the AI provider / model at runtime.
///
/// Vision Next-Term §3.1 (`scenario_longterm_user_accelerates`):
/// > "Student says 'Switch to Ollama instead of OpenRouter.' The mentor calls
/// > `switch_provider` and responds with confirmation."
///
/// Switching providers rewrites the student's AI configuration, so — per
/// `agent_must_read.md` §Mentor (no silent commitment changes) — the first
/// call only proposes and nothing is applied; the student taps Confirm in
/// the app UI (see [confirmProposal]) and only a second call with the same
/// arguments plus the confirmed token performs the switch. A token echoed
/// back by the model in the same agent turn switches nothing.
///
/// The tool validates the provider name and optional arguments, then delegates
/// the actual configuration update to [onSwitch] — a callback that, in production,
/// updates the Riverpod [StateProvider]s (`apiKeyProvider`, `llmProviderProvider`,
/// `apiBaseUrlProvider`, `selectedModelProvider`) and persists to Hive via
/// `SettingsController.updateSettings`. In tests this callback is a simple
/// recording stub.
///
/// Ollama (local) does not require an API key; all other providers require one.
class SwitchProviderTool extends AgentTool {
  static final Logger _logger = const Logger('SwitchProviderTool');

  /// Updates the provider configuration. Returns [Result.success] when the
  /// configuration was applied, or [Result.failure] with a human-readable error.
  final Future<Result<void>> Function({
    required LlmProvider provider,
    required String? apiKey,
    required String? baseUrl,
    required String? model,
  }) onSwitch;

  final ConfirmationGate _gate;

  SwitchProviderTool({
    required this.onSwitch,
    ConfirmationGate? confirmationGate,
  }) : _gate = confirmationGate ?? ConfirmationGate();

  @override
  String get name => 'switch_provider';

  @override
  String get description =>
      'Propose switching the active AI provider (openRouter, ollama, openAI, custom) '
      'and optionally updating the API key, base URL, and model. '
      'IMPORTANT: the first call only creates a proposal and returns '
      'requiresConfirmation=true plus a confirmationToken; it does NOT switch '
      'anything. Present the proposed provider and model to the student and '
      'ask them to explicitly confirm in the app UI. A token you echo back '
      'yourself never switches anything: the student must tap Confirm first, '
      'and only then may this tool be called again with the SAME arguments '
      'plus the returned confirmationToken. Never claim the provider was '
      'switched before the confirmation call succeeds. '
      'Ollama is local and does not require an API key; all other providers do. '
      'After switching, the new configuration takes effect for subsequent chats.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'provider': {
            'type': 'string',
            'description':
                'Provider name: openRouter, ollama, openAI, or custom. Required.',
            'enum': LlmProvider.values.map((p) => p.name).toList(),
          },
          'apiKey': {
            'type': 'string',
            'description': 'API key for the new provider. Required for '
                'openRouter, openAI, and custom. Omit for ollama (local).',
          },
          'baseUrl': {
            'type': 'string',
            'description': 'Base URL for custom providers. '
                'Ignored for openRouter and openAI (uses defaults).',
          },
          'model': {
            'type': 'string',
            'description': 'Model ID. If omitted, a sensible default '
                'for the provider is used.',
          },
          'confirmationToken': {
            'type': 'string',
            'description':
                'The confirmationToken returned by the first (proposal) call. '
                'It becomes usable only after the student taps Confirm in the '
                'app UI. Never pass a token the student has not confirmed; '
                'omit it to create a proposal.',
          },
        },
        'required': ['provider'],
      };

  /// Converts a provider name string to [LlmProvider].
  /// Returns `null` if the name is not a valid provider.
  static LlmProvider? parseProvider(String? name) {
    if (name == null || name.isEmpty) return null;
    final normalized = name.normalized;
    for (final p in LlmProvider.values) {
      if (p.name.toLowerCase() == normalized) return p;
    }
    return null;
  }

  /// Records an explicit student confirmation performed OUTSIDE the agent
  /// loop (a UI tap on the proposal card). Returns `true` when [token] names
  /// a live pending proposal. Model tool calls must never invoke this; only
  /// the presentation layer calls it in response to a real user gesture.
  bool confirmProposal(String token) => _gate.confirm(token.trim());

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final providerName = args['provider'] as String? ?? '';
    final provider = parseProvider(providerName);

    if (provider == null) {
      final validNames = LlmProvider.values.map((p) => p.name).join(', ');
      _logger.w('Unknown provider requested: "$providerName" '
          '(valid: $validNames)');
      return {
        'success': false,
        'error':
            'Unknown provider: "$providerName". Valid providers: $validNames',
      };
    }

    final apiKey = args['apiKey'] as String?;
    final baseUrl = args['baseUrl'] as String?;
    final model = args['model'] as String?;

    // Ollama is local and does not require an API key.
    // All other providers require a non-empty API key.
    if (provider != LlmProvider.ollama) {
      if (apiKey == null || apiKey.normalized.isEmpty) {
        _logger.w('Provider switch to $providerName rejected: API key required');
        return {
          'success': false,
          'error': 'API key is required for provider: $providerName',
          'provider': providerName,
        };
      }
    }

    // Determine the effective model: use the provided one, or fall back to
    // the provider's default model.
    final effectiveModel =
        (model != null && model.isNotEmpty) ? model : defaultModelForProvider(provider);

    final proposal = <String, dynamic>{
      'provider': providerName,
      if (apiKey != null) 'apiKey': apiKey,
      if (baseUrl != null) 'baseUrl': baseUrl,
      if (model != null) 'model': model,
    };

    final token = args['confirmationToken']?.toString().trim() ?? '';
    if (token.isEmpty) {
      final newToken = _gate.propose(proposal);
      return {
        'success': false,
        'requiresConfirmation': true,
        'confirmationToken': newToken,
        'proposal': proposal,
        // LLM-facing invariant English per AGENTS.md; the model paraphrases
        // this for the student.
        'message':
            'No provider has been switched. Present this proposal to the '
            'student (switch to $providerName with model $effectiveModel) and '
            'ask them to explicitly confirm in the app UI. A token you echo '
            'back yourself never switches anything; only after the student '
            'taps Confirm may you call switch_provider again with the same '
            'arguments plus confirmationToken "$newToken".',
      };
    }

    if (!_gate.consume(token, proposal)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, does '
            'not match these arguments, or was never confirmed by the student '
            'in the app UI. Nothing was switched. Present the proposal again '
            '(call switch_provider without a token) and ask the student to '
            'confirm in the app UI.',
      };
    }

    // Apply the configuration update via the callback.
    final result = await onSwitch(
      provider: provider,
      apiKey: apiKey,
      baseUrl: baseUrl,
      model: effectiveModel,
    );

    return {
      'success': result.isSuccess,
      'provider': providerName,
      'model': effectiveModel,
      // Never echo the raw key: the result is sent back to the model and
      // persisted to conversation memory, so only a presence flag is safe.
      'apiKeySet': apiKey != null && apiKey.isNotEmpty,
      if (result.isSuccess)
        'message': 'Switched to $providerName with model $effectiveModel.'
      else
        'error': result.error ?? 'Unknown error switching provider.',
    };
  }
}
