import 'package:studyking/core/constants/llm_defaults.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Agent tool that switches the AI provider / model at runtime.
///
/// Vision Next-Term §3.1 (`scenario_longterm_user_accelerates`):
/// > "Student says 'Switch to Ollama instead of OpenRouter.' The mentor calls
/// > `switch_provider` and responds with confirmation."
///
/// The tool validates the provider name and optional arguments, then delegates
/// the actual configuration update to [onSwitch] — a callback that, in production,
/// persists provider/endpoint/model via `SettingsController.updateSettings`,
/// saves the API key through `SecureApiKeyService`, and then updates the
/// Riverpod [StateProvider]s (`apiKeyProvider`, `llmProviderProvider`,
/// `apiBaseUrlProvider`, `selectedModelProvider`) so the switch survives a
/// restart (#2125). In tests this callback is a simple recording stub.
///
/// The API key is NEVER accepted through chat (#2500): a key carried as a
/// tool argument has already travelled through the prompt to the previous
/// provider and into plaintext conversation memory. The key is resolved
/// from the secure stored settings via [resolveStoredApiKey] instead; when
/// no stored key exists the switch fails and directs the student to the
/// API configuration screen's secure fields. Ollama (local) needs no key.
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

  /// Resolves the API key already stored in secure settings for [provider].
  /// Returns null/empty when no key is stored. This is the ONLY source of
  /// key material for a switch — tool arguments are never consulted.
  final Future<String?> Function(LlmProvider provider)? resolveStoredApiKey;

  SwitchProviderTool({
    required this.onSwitch,
    this.resolveStoredApiKey,
  });

  @override
  String get name => 'switch_provider';

  @override
  String get description =>
      'Switch the active AI provider (openRouter, ollama, openAI, custom) '
      'and optionally update the base URL and model. Use this only '
      'after the student explicitly confirms they want to switch providers. '
      'Never ask for or accept an API key in chat: the key is read from the '
      'secure stored settings (Settings API configuration). Ollama is local '
      'and does not require an API key. '
      'After switching, the new configuration takes effect from the next turn '
      'onwards; the current reply finishes with the previous provider.';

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

    final baseUrl = args['baseUrl'] as String?;
    final model = args['model'] as String?;

    // A custom provider without a base URL has nowhere safe to send its
    // key: reject before the callback so no other host is ever paired
    // with the custom credential (#985).
    if (provider == LlmProvider.custom &&
        (baseUrl == null || baseUrl.trim().isEmpty)) {
      _logger.w('Provider switch to custom rejected: base URL required');
      return {
        'success': false,
        'error': 'Base URL required for custom provider',
        'provider': providerName,
      };
    }

    // args['apiKey'] is deliberately never read (#2500): a key supplied as a
    // tool argument has already travelled through the chat prompt to the
    // current provider and into conversation memory. The only key source is
    // the secure stored settings via [resolveStoredApiKey].
    // One capability rule from LlmConfiguration: Ollama, or a custom provider
    // at a loopback/LAN endpoint, runs keyless (#1030); every other provider
    // needs a non-empty API key.
    String? apiKey;
    var keyReadFailed = false;
    if (provider != LlmProvider.ollama) {
      try {
        apiKey = await resolveStoredApiKey?.call(provider);
      } catch (e) {
        _logger.w('Stored API key lookup failed for $providerName', e);
        keyReadFailed = true;
      }
    }
    // One capability rule from LlmConfiguration: Ollama, or a custom provider
    // at a loopback/LAN endpoint, runs keyless (#1030); every other provider
    // needs a non-empty API key.
    if (!LlmConfiguration.isKeylessEndpoint(provider, baseUrl)) {
      if (keyReadFailed) {
        return {
          'success': false,
          'error': 'The stored API key for $providerName could not be read '
              'from secure storage, so nothing was changed. Ask the student '
              'to try again, or to check the key in Settings (API '
              'configuration); never ask them to paste it in chat.',
          'provider': providerName,
          'apiKeySet': false,
        };
      }
      if (apiKey == null || apiKey.normalized.isEmpty) {
        _logger.w('Provider switch to $providerName rejected: '
            'no stored API key');
        return {
          'success': false,
          'error': 'No stored API key for provider: $providerName. Ask the '
              'student to add their API key in Settings (API configuration) '
              '— never ask them to paste a key in chat.',
          'provider': providerName,
          'apiKeySet': false,
        };
      }
    }

    // Determine the effective model: use the provided one, or fall back to
    // the provider's default model.
    final effectiveModel =
        (model != null && model.isNotEmpty) ? model : defaultModelForProvider(provider);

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
        'message': 'Switched to $providerName with model $effectiveModel. '
            'The new provider takes effect from the next turn.'
      else
        'error': result.error ?? 'Unknown error switching provider.',
    };
  }
}
