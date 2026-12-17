import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/url_utils.dart';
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
    // Parse defensively (#1425): one malformed record (numeric pricing,
    // non-map provider values, non-string id, ...) must never abort the
    // whole catalog, so no field is read with a hard cast.
    final map = data is Map ? data : const <String, dynamic>{};
    String? id = map['id']?.toString();
    String? name = map['name']?.toString();
    final providers = map['providers'];
    String? provider;
    if (providers is Map && providers.values.isNotEmpty) {
      final firstProvider = providers.values.first;
      if (firstProvider is Map) {
        provider = firstProvider['id']?.toString();
      }
    }
    String? contextLength = map['context_length']?.toString();
    final pricingData = map['pricing'];
    String? pricing;
    if (pricingData is Map) {
      pricing = pricingData['prompt']?.toString();
    } else if (pricingData != null) {
      pricing = pricingData.toString();
    }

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

  factory AiModel.fromOpenAI(dynamic data, {String provider = 'OpenAI'}) {
    final id = data['id'] as String? ?? 'unknown';
    return AiModel(
      id: id,
      name: id.replaceAll('-', ' ').replaceAll('_', ' '),
      provider: provider,
    );
  }
}

class ModelListingService {
  final String _apiKey;
  final String _baseUrl;
  final http.Client _httpClient;
  final LlmProvider? _provider;
  bool _disposed = false;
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

  /// Closes the underlying [http.Client] and releases its connection pool
  /// (#1421). Idempotent: [fetchAvailableModels] disposes the client when the
  /// listing ends, and callers dispose again from their timeout handler so an
  /// abandoned request is actually aborted.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _httpClient.close();
  }

  /// The single base URL used for both validation and the actual request
  /// for [activeProvider]: an explicitly configured [_baseUrl] (gateway /
  /// proxy) when present, otherwise the default host for the *active*
  /// provider. Resolving from the active provider (not the constructor
  /// [_provider]) means an explicit `fetchAvailableModels(provider: X)`
  /// override validates and queries X's host.
  String _requestBaseUrl(LlmProvider activeProvider) {
    final configured = _baseUrl.trim();
    if (configured.isNotEmpty) {
      return stripTrailingSlashes(configured);
    }
    switch (activeProvider) {
      case LlmProvider.ollama:
        return stripTrailingSlashes(ApiConfig.ollamaDefaultUrl);
      case LlmProvider.openAI:
        return stripTrailingSlashes(ApiConfig.openAIDefaultUrl);
      case LlmProvider.openRouter:
        return stripTrailingSlashes(ApiConfig.openRouterBaseUrlString);
      case LlmProvider.custom:
        // No safe default exists for a custom endpoint: returning another
        // provider's host here would send the custom provider's key there.
        // Callers fail closed via the guard in [fetchAvailableModels].
        return stripTrailingSlashes(_baseUrl);
    }
  }

  Future<Result<List<AiModel>>> fetchAvailableModels({LlmProvider? provider}) async {
    final activeProvider = provider ?? _provider ?? LlmProvider.openRouter;
    try {
      // A custom provider without an explicit base URL has nowhere safe to
      // send the request: fail without performing any HTTP call so the custom
      // key is never transmitted to another provider's host.
      if (activeProvider == LlmProvider.custom && _baseUrl.isEmpty) {
        return Result.failure('Base URL required for custom provider');
      }
      // Resolve once so the URL validated by the guard below is exactly the
      // URL every _fetch*Models path requests.
      final requestBaseUrl = _requestBaseUrl(activeProvider);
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
          return Result.success(
            await _fetchOpenAIModels(requestBaseUrl, providerLabel: 'Custom'),
          );
      }
    } catch (e) {
      _logger.w('Error fetching models', e);
      return Result.failure(e.toString());
    } finally {
      // Every outcome (success, guard rejection, error) releases the client;
      // on timeout the caller's dispose aborts the still-pending request.
      dispose();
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
      final models = data is Map ? data['data'] : null;
      if (models is! List) {
        _logger.w('Malformed OpenRouter models response: no data list');
        return [];
      }
      final parsed = <AiModel>[];
      for (final model in models) {
        // Skip one malformed record instead of losing the whole catalog
        // (#1425); valid records around it are still returned.
        if (model is! Map) {
          _logger.w('Skipping malformed OpenRouter model record: $model');
          continue;
        }
        parsed.add(AiModel.fromOpenRouter(model));
      }
      return parsed;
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

  Future<List<AiModel>> _fetchOpenAIModels(
    String requestBaseUrl, {
    String providerLabel = 'OpenAI',
  }) async {
    final response = await _httpClient.get(
      Uri.parse('$requestBaseUrl/models'),
      headers: {
        'Authorization': '${ApiConfig.bearerAuth}$_apiKey',
      },
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      final models = data['data'] as List;
      return models
          .map((model) => AiModel.fromOpenAI(model, provider: providerLabel))
          .toList();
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
