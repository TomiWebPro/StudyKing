import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/constants/app_build_config.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart' show AiModel;
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Supported AI inference providers.
enum LlmProvider {
  openRouter,
  ollama,
  openAI,
  openCodeGo,
  custom;

  /// Parses a stored provider name, or null when it is unknown.
  ///
  /// Callers must fail closed on null instead of guessing a default: the
  /// stored name is the only record of the student's choice (#977).
  static LlmProvider? tryParse(String? name) {
    for (final provider in values) {
      if (provider.name == name) return provider;
    }
    return null;
  }
}

/// Wire protocol family used by an [LlmProvider].
///
/// Only genuinely different wire protocols belong here; per-provider URLs,
/// headers, model parsing, capability flags, and UI copy live as data on
/// [LlmProviderProfile].
enum LlmWireProtocol { openAICompatible, ollama }

/// Curated fallback list of OpenCode Go chat models when live discovery has not
/// loaded yet or is unavailable offline.
const List<String> openCodeGoCuratedModels = [
  'kimi-k3',
  'kimi-k3.1-pro',
  'glm-5.3',
  'glm-5.3-flash',
  'glm-5.4',
  'deepseek-v4.1-flash',
  'deepseek-v4-pro',
  'claude-haiku-5-5',
  'gpt-6-luna',
  'gpt-5.6-luna',
  'gemini-4-argon',
  'grok-4.7',
  'minimax-m4',
  'minimax-m3.1-flash',
  'qwen4-max',
  'qwen3.8-flash',
  'hy4',
  'hy4-flash',
  'step-5',
  'iceman-contributor-free',
  'subq-savant-1.4-free',
];

/// Declarative capability and configuration bundle for an [LlmProvider].
///
/// Consolidates base URL resolution/normalization, request headers, model
/// catalog decoding/filtering, capability flags, defaults, and localized UI
/// hints so adding a new provider requires one profile entry rather than
/// editing switch statements across services and screens.
class LlmProviderProfile {
  final LlmProvider provider;
  final LlmWireProtocol wireProtocol;
  final String Function(AppLocalizations l10n) displayName;
  final String modelListProviderName;
  final String Function() _defaultBaseUrl;
  final String Function(String rawUrl)? _normalizeBaseUrl;
  final String chatPath;
  final String embeddingsPath;
  final String modelsPath;
  final String modelsListKey;
  final bool requiresApiKey;
  final bool allowsLocalHttp;
  final bool requiresExplicitBaseUrl;
  final bool prefersSelectedModelForAllTasks;
  final bool autoLoadModelsOnSelect;
  final bool isRecommended;
  final String defaultModel;
  final String cheapDefaultModel;
  final String multimodalDefaultModel;
  final List<String> curatedModels;
  final String Function(AppLocalizations l10n) apiKeyHint;
  final String Function(AppLocalizations l10n) _keyDescription;
  final String Function(AppLocalizations l10n) _setupGuide;
  final AiModel Function(dynamic data) parseModel;
  final bool Function(dynamic data)? filterModel;
  final Map<String, String> Function({
    required String apiKey,
    String? sessionId,
    required String feature,
    required bool forModels,
  })? _extraHeaders;

  const LlmProviderProfile({
    required this.provider,
    required this.wireProtocol,
    required this.displayName,
    required this.modelListProviderName,
    required String Function() defaultBaseUrl,
    String Function(String rawUrl)? normalizeBaseUrl,
    this.chatPath = '/chat/completions',
    this.embeddingsPath = '/embeddings',
    this.modelsPath = '/models',
    this.modelsListKey = 'data',
    this.requiresApiKey = true,
    this.allowsLocalHttp = false,
    this.requiresExplicitBaseUrl = false,
    this.prefersSelectedModelForAllTasks = false,
    this.autoLoadModelsOnSelect = false,
    this.isRecommended = false,
    required this.defaultModel,
    required this.cheapDefaultModel,
    required this.multimodalDefaultModel,
    this.curatedModels = const [],
    required this.apiKeyHint,
    required String Function(AppLocalizations l10n) keyDescription,
    required String Function(AppLocalizations l10n) setupGuide,
    required this.parseModel,
    this.filterModel,
    Map<String, String> Function({
      required String apiKey,
      String? sessionId,
      required String feature,
      required bool forModels,
    })? extraHeaders,
  })  : _defaultBaseUrl = defaultBaseUrl,
        _normalizeBaseUrl = normalizeBaseUrl,
        _keyDescription = keyDescription,
        _setupGuide = setupGuide,
        _extraHeaders = extraHeaders;

  /// Default base URL for this provider (empty for `custom`).
  String get defaultBaseUrl => _defaultBaseUrl();

  /// Localized API key description for this provider.
  String keyDescription(AppLocalizations l10n) => _keyDescription(l10n);

  /// Localized setup guide text for this provider.
  String setupGuide(AppLocalizations l10n) => _setupGuide(l10n);

  /// Normalizes [rawUrl] using this provider's rules, falling back to
  /// [defaultBaseUrl] when empty and stripping trailing slashes.
  String normalizeBaseUrl(String rawUrl) {
    final customNormalizer = _normalizeBaseUrl;
    if (customNormalizer != null) {
      return customNormalizer(rawUrl);
    }
    final trimmed = rawUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (trimmed.isNotEmpty) return trimmed;
    return defaultBaseUrl.replaceFirst(RegExp(r'/+$'), '');
  }

  /// Builds HTTP headers for chat, streaming, or embeddings requests.
  Map<String, String> buildHeaders({
    required String apiKey,
    String? sessionId,
    String feature = 'general',
  }) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (requiresApiKey && apiKey.isNotEmpty)
        'Authorization': '${ApiConfig.bearerAuth}$apiKey',
    };
    final extra = _extraHeaders?.call(
      apiKey: apiKey,
      sessionId: sessionId,
      feature: feature,
      forModels: false,
    );
    if (extra != null) headers.addAll(extra);
    return headers;
  }

  /// Builds HTTP headers for model catalog discovery (`GET /models` or `/api/tags`).
  Map<String, String>? buildModelsHeaders({required String apiKey}) {
    final headers = <String, String>{};
    if (requiresApiKey && apiKey.isNotEmpty) {
      headers['Authorization'] = '${ApiConfig.bearerAuth}$apiKey';
    }
    final extra = _extraHeaders?.call(
      apiKey: apiKey,
      sessionId: null,
      feature: 'models',
      forModels: true,
    );
    if (extra != null) headers.addAll(extra);
    return headers.isEmpty ? null : headers;
  }

  static final Map<LlmProvider, LlmProviderProfile> _profiles = {
    LlmProvider.openRouter: LlmProviderProfile(
      provider: LlmProvider.openRouter,
      wireProtocol: LlmWireProtocol.openAICompatible,
      displayName: (_) => 'OpenRouter',
      modelListProviderName: 'OpenRouter',
      defaultBaseUrl: () => ApiConfig.openRouterBaseUrlString,
      isRecommended: true,
      defaultModel: 'google/gemini-3.5-flash',
      cheapDefaultModel: 'google/gemma-3-4b-it',
      multimodalDefaultModel: 'google/gemini-2.5-flash-lite',
      apiKeyHint: (l10n) => l10n.apiKeyHint,
      keyDescription: (l10n) => l10n.apiKeyDescription,
      setupGuide: (l10n) => l10n.openRouterSetupGuide,
      parseModel: AiModel.fromOpenRouter,
      extraHeaders: ({
        required String apiKey,
        String? sessionId,
        required String feature,
        required bool forModels,
      }) =>
          {'HTTP-Referer': BuildConfig.appName},
    ),
    LlmProvider.ollama: LlmProviderProfile(
      provider: LlmProvider.ollama,
      wireProtocol: LlmWireProtocol.ollama,
      displayName: (_) => 'Ollama',
      modelListProviderName: 'Ollama',
      defaultBaseUrl: () => ApiConfig.ollamaDefaultUrl,
      chatPath: '/api/chat',
      embeddingsPath: '/api/embeddings',
      modelsPath: '/api/tags',
      modelsListKey: 'models',
      requiresApiKey: false,
      allowsLocalHttp: true,
      defaultModel: 'llama3',
      cheapDefaultModel: 'llama3.2',
      multimodalDefaultModel: 'llava',
      apiKeyHint: (l10n) => l10n.localProviderNoKeyHint,
      keyDescription: (l10n) => l10n.localProviderNoKeyNeeded('Ollama'),
      setupGuide: (l10n) => l10n.ollamaSetupGuide,
      parseModel: AiModel.fromOllama,
    ),
    LlmProvider.openAI: LlmProviderProfile(
      provider: LlmProvider.openAI,
      wireProtocol: LlmWireProtocol.openAICompatible,
      displayName: (_) => 'OpenAI',
      modelListProviderName: 'OpenAI',
      defaultBaseUrl: () => ApiConfig.openAIDefaultUrl,
      defaultModel: 'gpt-4o-mini',
      cheapDefaultModel: 'gpt-4o-mini',
      multimodalDefaultModel: 'gpt-4o-mini',
      apiKeyHint: (l10n) => l10n.openAiApiKeyHint,
      keyDescription: (l10n) => l10n.openAiKeyDescription,
      setupGuide: (l10n) => l10n.openAiSetupGuide,
      parseModel: AiModel.fromOpenAI,
    ),
    LlmProvider.openCodeGo: LlmProviderProfile(
      provider: LlmProvider.openCodeGo,
      wireProtocol: LlmWireProtocol.openAICompatible,
      displayName: (_) => 'OpenCode Go',
      modelListProviderName: 'OpenCode Go',
      defaultBaseUrl: () => ApiConfig.openCodeGoBaseUrlString,
      normalizeBaseUrl: ApiConfig.normalizeOpenCodeGoBaseUrl,
      prefersSelectedModelForAllTasks: true,
      autoLoadModelsOnSelect: true,
      defaultModel: 'kimi-k3',
      cheapDefaultModel: 'kimi-k3',
      multimodalDefaultModel: 'kimi-k3',
      curatedModels: openCodeGoCuratedModels,
      apiKeyHint: (l10n) => l10n.openCodeGoApiKeyHint,
      keyDescription: (l10n) => l10n.openCodeGoApiKeyDescription,
      setupGuide: (l10n) => l10n.openCodeGoSetupGuide,
      parseModel: AiModel.fromOpenCodeGo,
      filterModel: (model) =>
          model is Map && (model['type'] == null || model['type'] == 'chat'),
      extraHeaders: ({
        required String apiKey,
        String? sessionId,
        required String feature,
        required bool forModels,
      }) {
        final headers = <String, String>{
          if (!kIsWeb) 'User-Agent': ApiConfig.openCodeGoUserAgent,
        };
        if (!forModels) {
          final sanitizedFeature =
              feature.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
          headers['x-opencode-session'] =
              (sessionId != null && sessionId.isNotEmpty)
                  ? sessionId
                  : 'studyking-$sanitizedFeature';
        }
        return headers;
      },
    ),
    LlmProvider.custom: LlmProviderProfile(
      provider: LlmProvider.custom,
      wireProtocol: LlmWireProtocol.openAICompatible,
      displayName: (l10n) => l10n.providerLabelCustom,
      modelListProviderName: 'OpenAI',
      defaultBaseUrl: () => '',
      requiresExplicitBaseUrl: true,
      prefersSelectedModelForAllTasks: true,
      defaultModel: 'gpt-4o-mini',
      cheapDefaultModel: 'gpt-4o-mini',
      multimodalDefaultModel: 'gpt-4o-mini',
      apiKeyHint: (l10n) => l10n.apiKeyHintCustom,
      keyDescription: (l10n) => l10n.customEndpointKeyDescription,
      setupGuide: (l10n) => l10n.apiBaseUrlDescription,
      parseModel: AiModel.fromOpenAI,
    ),
  };

  /// Whether [url] passes the shared endpoint guard for this provider's
  /// protocol and locality (Ollama and custom local servers may use plaintext
  /// loopback/LAN http; hosted providers must use https).
  bool isEndpointAllowed(String url) => isAllowedEndpoint(
        url,
        ollama: wireProtocol == LlmWireProtocol.ollama,
        localService: provider == LlmProvider.custom,
      );

  /// Returns the profile for [provider].
  static LlmProviderProfile forProvider(LlmProvider provider) =>
      _profiles[provider]!;

  /// Known non-empty default base URLs across all providers.
  static List<String> get knownDefaultUrls => _profiles.values
      .map((p) => p.defaultBaseUrl)
      .where((u) => u.isNotEmpty)
      .toList(growable: false);
}

/// Convenience accessor for [LlmProviderProfile] from an [LlmProvider].
extension LlmProviderProfileX on LlmProvider {
  /// Returns the [LlmProviderProfile] describing this provider.
  LlmProviderProfile get profile => LlmProviderProfile.forProvider(this);
}
