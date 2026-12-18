import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/logger.dart';
import 'llm_chat_service.dart';

class AiModel {
  final String id;
  final String name;
  final String provider;
  final String? contextLength;
  final String? pricing;

  const AiModel({
    required this.id,
    required this.name,
    required this.provider,
    this.contextLength,
    this.pricing,
  });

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

    return AiModel(id: id, name: name, provider: provider);
  }

  factory AiModel.fromOllama(dynamic data) {
    final name = data['name'] as String? ?? 'unknown';
    return AiModel(
      id: name,
      name: name.replaceAll(':', ' ').replaceAll('-', ' '),
      provider: 'Ollama',
    );
  }

  factory AiModel.fromOpenAI(dynamic data) {
    final id = data['id'] as String? ?? 'unknown';
    return AiModel(
      id: id,
      name: id.replaceAll('-', ' ').replaceAll('_', ' '),
      provider: 'OpenAI',
    );
  }

  factory AiModel.fromOpenCodeGo(dynamic data) {
    final id = data['id'] as String? ?? 'unknown';
    final rawName = (data['name'] as String?)?.trim();
    final name = (rawName != null && rawName.isNotEmpty)
        ? rawName
        : id.replaceAll('-', ' ').replaceAll('_', ' ');
    final limit = data['limit'] as Map?;
    final contextLength = limit?['context']?.toString();
    final cost = data['cost'] as Map?;
    final textCost = cost?['text'] as Map?;
    final inputCost = textCost?['input'] as Map?;
    final pricing = inputCost?['price']?.toString();
    return AiModel(
      id: id,
      name: name,
      provider: 'OpenCode Go',
      contextLength: contextLength,
      pricing: pricing,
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
      if (activeProvider == LlmProvider.openCodeGo) {
        return ApiConfig.normalizeOpenCodeGoBaseUrl(configured);
      }
      return configured.replaceFirst(RegExp(r'/+$'), '');
    }
    switch (activeProvider) {
      case LlmProvider.ollama:
        return ApiConfig.ollamaDefaultUrl;
      case LlmProvider.openAI:
        return ApiConfig.openAIDefaultUrl;
      case LlmProvider.openRouter:
        return ApiConfig.openRouterBaseUrlString;
      case LlmProvider.openCodeGo:
        return ApiConfig.openCodeGoBaseUrlString;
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
          return await _fetchOllamaModels(requestBaseUrl);
        case LlmProvider.openAI:
          return await _fetchOpenAIModels(requestBaseUrl);
        case LlmProvider.openRouter:
          return await _fetchOpenRouterModels(requestBaseUrl);
        case LlmProvider.openCodeGo:
          return await _fetchOpenCodeGoModels(requestBaseUrl);
        case LlmProvider.custom:
          return await _fetchOpenAIModels(requestBaseUrl);
      }
    } catch (e) {
      _logger.w('Error fetching models', e);
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    }
  }

  /// Fetches and parses a model catalog.
  ///
  /// An empty list is only ever returned for a verified-empty 200 response:
  /// any non-200 status or unparseable body is a [Result.failure], so callers
  /// can never mistake an auth/server error for "this provider has no models".
  Future<Result<List<AiModel>>> _requestModels({
    required String url,
    required String providerName,
    required String listKey,
    required AiModel Function(dynamic model) parse,
    bool Function(dynamic model)? filter,
    Map<String, String>? headers,
  }) async {
    final response = await _httpClient.get(Uri.parse(url), headers: headers);

    if (response.statusCode != 200) {
      final message =
          'Failed to fetch $providerName models: HTTP ${response.statusCode}';
      _logger.w(message);
      return Result.failure(message, errorKind: classifyResultError(message));
    }

    try {
      final decoded = json.decode(response.body);
      final models = decoded is Map<String, dynamic> ? decoded[listKey] : null;
      if (models is! List) {
        final message =
            'Malformed $providerName models response: missing "$listKey" list';
        _logger.w(message);
        return Result.failure(message,
            errorKind: ResultErrorKind.malformedResponse);
      }
      final filtered = filter == null ? models : models.where(filter);
      return Result.success(filtered.map(parse).toList());
    } catch (e) {
      _logger.w('Malformed $providerName models response', e);
      return Result.failure('Malformed $providerName models response: $e',
          errorKind: ResultErrorKind.malformedResponse);
    }
  }

  Future<Result<List<AiModel>>> _fetchOpenRouterModels(String requestBaseUrl) {
    return _requestModels(
      url: '$requestBaseUrl/models',
      providerName: 'OpenRouter',
      listKey: 'data',
      parse: AiModel.fromOpenRouter,
      headers: {
        'Authorization': '${ApiConfig.bearerAuth}$_apiKey',
        'HTTP-Referer': BuildConfig.appName,
      },
    );
  }

  Future<Result<List<AiModel>>> _fetchOllamaModels(String requestBaseUrl) {
    return _requestModels(
      url: '$requestBaseUrl/api/tags',
      providerName: 'Ollama',
      listKey: 'models',
      parse: AiModel.fromOllama,
    );
  }

  Future<Result<List<AiModel>>> _fetchOpenAIModels(String requestBaseUrl) {
    return _requestModels(
      url: '$requestBaseUrl/models',
      providerName: 'OpenAI',
      listKey: 'data',
      parse: AiModel.fromOpenAI,
      headers: {
        'Authorization': '${ApiConfig.bearerAuth}$_apiKey',
      },
    );
  }

  Future<Result<List<AiModel>>> _fetchOpenCodeGoModels(String requestBaseUrl) {
    return _requestModels(
      url: '$requestBaseUrl/models',
      providerName: 'OpenCode Go',
      listKey: 'data',
      parse: AiModel.fromOpenCodeGo,
      filter: (model) =>
          model is Map && (model['type'] == null || model['type'] == 'chat'),
      headers: {
        if (_apiKey.isNotEmpty)
          'Authorization': '${ApiConfig.bearerAuth}$_apiKey',
        if (!kIsWeb) 'User-Agent': ApiConfig.openCodeGoUserAgent,
      },
    );
  }

  /// Resolves [id] against a fetched model list.
  ///
  /// A missing model is a [Result.failure] (`modelNotFound`) rather than a
  /// fabricated default entry: the caller decides whether to fall back for
  /// display or surface the failure.
  Result<AiModel> getModelById(String id, List<AiModel> models) {
    for (final model in models) {
      if (model.id == id) return Result.success(model);
    }
    final message = 'Model not found: $id';
    _logger.w(message);
    return Result.failure(message, errorKind: ResultErrorKind.modelNotFound);
  }
}
