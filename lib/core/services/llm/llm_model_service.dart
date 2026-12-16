import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/string_extensions.dart';
import 'llm_chat_service.dart';

class AiModel {
  final String id;
  final String name;
  final String provider;
  final String? contextLength;
  final String? pricing;

  /// Whether this model can serve chat/completion calls.
  ///
  /// Provider listings also contain non-chat models (embeddings, TTS,
  /// whisper, image generation, moderation). Offering one of those as the
  /// app's chat model makes every tutor/mentor/lesson completion fail, so
  /// the settings pickers filter on this flag (#2580).
  final bool isChatCapable;

  const AiModel({
    required this.id,
    required this.name,
    required this.provider,
    this.contextLength,
    this.pricing,
    this.isChatCapable = true,
  });

  /// Model-id prefixes that never serve chat completions (OpenAI-style
  /// listings: embeddings, speech, transcription, image generation,
  /// moderation).
  static const List<String> _nonChatIdPrefixes = [
    'text-embedding',
    'tts-',
    'whisper-',
    'dall-e',
    'omni-moderation',
    'text-moderation',
  ];

  /// Model-id fragments that identify non-chat families regardless of the
  /// provider (Ollama embeddings such as `nomic-embed-text`,
  /// `mxbai-embed-large`, `all-minilm`, `bge-m3`, and OpenRouter embedding
  /// entries like `openai/text-embedding-3-small`).
  static const List<String> _nonChatIdFragments = [
    'embed',
    'all-minilm',
    'bge-',
    'bge_',
  ];

  /// Whether [id] names a chat-capable model. Used to populate
  /// [isChatCapable] in every listing factory.
  static bool isChatCapableId(String id) {
    final normalizedId = id.normalized;
    if (_nonChatIdPrefixes.any(normalizedId.startsWith)) return false;
    if (_nonChatIdFragments.any(normalizedId.contains)) return false;
    return true;
  }

  factory AiModel.fromOpenRouter(dynamic data) {
    String? id = data['id'] as String?;
    String? name = data['name'] as String?;
    dynamic providers = data['providers'] as Map?;
    String? provider = providers?.values.isNotEmpty == true 
        ? providers?.values.first['id'] as String?
        : null;
    String? contextLength = data['context_length']?.toString();
    String? pricing = (data['pricing'] as Map?)?['prompt'] as String?;

    id ??= 'unknown';

    if (name == null) {
      final parts = id.split('/');
      name = parts.last.replaceAll(':', '').replaceAll('-', ' ');
    }

    if (provider == null || provider.isEmpty) {
      provider = 'Unknown';
    }

    return AiModel(
      id: id,
      name: name,
      provider: provider,
      contextLength: contextLength,
      pricing: pricing,
      isChatCapable: isChatCapableId(id),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiModel &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          provider == other.provider;

  @override
  int get hashCode => Object.hash(id, name, provider);

  @override
  String toString() => 'AiModel(id: $id, name: $name, provider: $provider)';

  factory AiModel.fromId(String id) {
    String name = id.split('/').last.replaceAll(':', '').replaceAll('-', ' ');
    String provider = 'Unknown';

    return AiModel(
      id: id,
      name: name,
      provider: provider,
      isChatCapable: isChatCapableId(id),
    );
  }

  factory AiModel.fromOllama(dynamic data) {
    final name = data['name'] as String? ?? 'unknown';
    return AiModel(
      id: name,
      name: name.replaceAll(':', ' ').replaceAll('-', ' '),
      provider: 'Ollama',
      isChatCapable: isChatCapableId(name),
    );
  }

  factory AiModel.fromOpenAI(dynamic data) {
    final id = data['id'] as String? ?? 'unknown';
    return AiModel(
      id: id,
      name: id.replaceAll('-', ' ').replaceAll('_', ' '),
      provider: 'OpenAI',
      isChatCapable: isChatCapableId(id),
    );
  }
}

class ModelListingService {
  final String _apiKey;
  final String _baseUrl;
  final http.Client _httpClient;
  final LlmProvider? _provider;
  static final Logger _logger = const Logger('ModelListingService');

  ModelListingService({
    required String apiKey,
    String baseUrl = '',
    http.Client? httpClient,
    LlmProvider? provider,
  })  : _apiKey = apiKey,
        _baseUrl = baseUrl,
        _httpClient = httpClient ?? http.Client(),
        _provider = provider;

  /// The single base URL used for both validation and the actual request
  /// for [activeProvider]: an explicitly configured [_baseUrl] (gateway /
  /// proxy) when present, otherwise the default host for the *active*
  /// provider. Resolving from the active provider (not the constructor
  /// [_provider]) means an explicit `fetchAvailableModels(provider: X)`
  /// override validates and queries X's host.
  String _requestBaseUrl(LlmProvider activeProvider) {
    final configured = _baseUrl.trim();
    if (configured.isNotEmpty) {
      return configured.replaceFirst(RegExp(r'/+$'), '');
    }
    switch (activeProvider) {
      case LlmProvider.ollama:
        return ApiConfig.ollamaDefaultUrl;
      case LlmProvider.openAI:
        return ApiConfig.openAIDefaultUrl;
      case LlmProvider.openRouter:
        return ApiConfig.openRouterBaseUrlString;
      case LlmProvider.custom:
        // No safe default exists for a custom endpoint: returning another
        // provider's host here would send the custom provider's key there.
        // Callers fail closed via the guard in [fetchAvailableModels].
        return _baseUrl;
    }
  }

  Future<Result<List<AiModel>>> fetchAvailableModels({LlmProvider? provider}) async {
    final activeProvider = provider ?? _provider ?? LlmProvider.openRouter;
    // A custom provider without an explicit base URL has nowhere safe to
    // send the request: fail without performing any HTTP call so the custom
    // key is never transmitted to another provider's host.
    if (activeProvider == LlmProvider.custom && _baseUrl.isEmpty) {
      return Result.failure('Base URL required for custom provider');
    }
    // Resolve once so the URL validated by the guard below is exactly the
    // URL every _fetch*Models path requests.
    final requestBaseUrl = _requestBaseUrl(activeProvider);
    try {
      if(!isAllowedEndpoint(requestBaseUrl,ollama:activeProvider==LlmProvider.ollama)) {
        return Result.failure('Insecure or invalid provider endpoint');
      }
      switch (activeProvider) {
        case LlmProvider.ollama:
          return Result.success(await _fetchOllamaModels(requestBaseUrl));
        case LlmProvider.openAI:
          return Result.success(await _fetchOpenAIModels(requestBaseUrl));
        case LlmProvider.openRouter:
          return Result.success(await _fetchOpenRouterModels(requestBaseUrl));
        case LlmProvider.custom:
          return Result.success(await _fetchOpenAIModels(requestBaseUrl));
      }
    } catch (e) {
      _logger.w('Error fetching models', e);
      return Result.failure(e.toString());
    }
  }

  Future<List<AiModel>> _fetchOpenRouterModels(String requestBaseUrl) async {
    final response = await _httpClient.get(
      Uri.parse('$requestBaseUrl/models'),
      headers: {
        'Authorization': '${ApiConfig.bearerAuth}$_apiKey',
        'HTTP-Referer': BuildConfig.appName,
      },
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      final models = data['data'] as List;
      return models.map((model) => AiModel.fromOpenRouter(model)).toList();
    } else {
      _logger.w('Failed to fetch OpenRouter models: ${response.statusCode}');
      return [];
    }
  }

  Future<List<AiModel>> _fetchOllamaModels(String requestBaseUrl) async {
    final response = await _httpClient.get(
      Uri.parse('$requestBaseUrl/api/tags'),
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      final models = data['models'] as List;
      return models.map((model) => AiModel.fromOllama(model)).toList();
    } else {
      _logger.w('Failed to fetch Ollama models: ${response.statusCode}');
      return [];
    }
  }

  Future<List<AiModel>> _fetchOpenAIModels(String requestBaseUrl) async {
    final response = await _httpClient.get(
      Uri.parse('$requestBaseUrl/models'),
      headers: {
        'Authorization': '${ApiConfig.bearerAuth}$_apiKey',
      },
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      final models = data['data'] as List;
      return models.map((model) => AiModel.fromOpenAI(model)).toList();
    } else {
      _logger.w('Failed to fetch OpenAI models: ${response.statusCode}');
      return [];
    }
  }

  AiModel? getModelById(String id, List<AiModel> models) {
    return models.firstWhere(
      (model) => model.id == id,
      orElse: () => AiModel.fromId(id),
    );
  }
}
