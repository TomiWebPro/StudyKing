import 'package:studyking/core/constants/llm_defaults.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_provider_profile.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Agent tool that switches the AI provider / model at runtime.
///
/// Vision Next-Term §3.1 (`scenario_longterm_user_accelerates`):
/// > "Student says 'Switch to Ollama instead of OpenRouter.' The mentor calls
/// > `switch_provider` and responds with confirmation."
///
/// The tool validates the provider name and optional model and files the
/// switch for the student to accept (#166). Accepting it delegates the actual
/// configuration update to [onSwitch] — a callback that, in production,
/// resolves the provider's endpoint and stored key, persists
/// provider/endpoint/model via `SettingsController.updateSettings`, and then
/// updates the Riverpod [StateProvider]s (`apiKeyProvider`,
/// `llmProviderProvider`, `apiBaseUrlProvider`, `selectedModelProvider`) so the
/// switch survives a restart (#2125). In tests this callback is a simple
/// recording stub.
///
/// Endpoint and API key are deliberately NOT part of the agent-callable
/// surface (#3470): a model-originated tool call must never repoint the LLM
/// host or replace the stored credential. Those belong to Settings.
///
/// Ollama (local), or a custom provider on a loopback/LAN endpoint (#1030),
/// runs without an API key; every other provider requires one already stored.
/// The callback fails closed when a required key is missing.
class SwitchProviderTool extends StudentConfirmedTool {
  static final Logger _logger = const Logger('SwitchProviderTool');

  /// Updates the provider configuration. Returns [Result.success] when the
  /// configuration was applied, or [Result.failure] with a human-readable error.
  final Future<Result<void>> Function({
    required LlmProvider provider,
    required String? model,
  }) onSwitch;

  SwitchProviderTool({
    required super.proposals,
    required this.onSwitch,
  });

  @override
  String get name => 'switch_provider';

  static final String _providerNames =
      LlmProvider.values.map((p) => p.name).join(', ');

  @override
  String get description =>
      'Switch the active AI provider ($_providerNames) '
      'and optionally the model. Use this only when the student explicitly '
      'asks to switch providers. The endpoint and API key are '
      'never changed by this tool: if the target provider has no stored key '
      '(or no custom endpoint is configured), the switch fails and the student '
      'must set it up in Settings first; never ask the student for a key in '
      'chat. Ollama is local and needs no key. '
      'After switching, the new provider and model are used for subsequent '
      'model calls; a call already in flight finishes on the previous provider. '
      '${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'provider': {
            'type': 'string',
            'description': 'Provider name: $_providerNames. Required.',
            'enum': LlmProvider.values.map((p) => p.name).toList(),
          },
          'model': {
            'type': 'string',
            'description': 'Model ID. If omitted, a sensible default '
                'for the provider is used.',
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

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final providerName = AgentTool.stringArg(args, 'provider') ?? '';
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

    // Any apiKey/baseUrl in [args] is ignored on purpose (#3470): the agent
    // surface cannot change the endpoint or the stored credential. Only the
    // provider and model are forwarded.
    final model = AgentTool.stringArg(args, 'model');

    // Determine the effective model: use the provided one, or fall back to
    // the provider's default model.
    final effectiveModel =
        (model != null && model.isNotEmpty) ? model : defaultModelForProvider(provider);

    return propose(
      {'provider': provider.name, 'model': effectiveModel},
      title: '',
    );
  }

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    final providerName = args['provider'] as String;
    final effectiveModel = args['model'] as String;
    final result = await onSwitch(
      provider: LlmProvider.values.byName(providerName),
      model: effectiveModel,
    );

    return {
      'success': result.isSuccess,
      'provider': providerName,
      'model': effectiveModel,
      if (result.isSuccess)
        'message': 'Switched to $providerName with model $effectiveModel. '
            'The new provider takes effect from the next model call.'
      else
        'error': result.error ?? 'Unknown error switching provider.',
    };
  }
}
