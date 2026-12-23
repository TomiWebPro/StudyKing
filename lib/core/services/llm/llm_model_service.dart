import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/bounded_body_stream.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/no_redirect_http_client.dart';
import '../../../core/utils/string_extensions.dart';
import 'llm_chat_service.dart';

/// Canonical identity of a model id in `<vendor>/<model>` form.
///
/// This is the single source of truth for splitting model ids: the [AiModel]
/// factories and the settings label read these fields instead of re-splitting
/// the raw id, so one model is identified the same way on every path.
class ModelIdentity {
  /// The vendor segment before the first `/`, or `''` when the id is not
  /// namespaced.
  final String vendor;

  /// The model part after the first `/` (the whole id when not namespaced).
  final String model;

  const ModelIdentity({required this.vendor, required this.model});

  factory ModelIdentity.parse(String id) {
    final separator = id.indexOf('/');
    if (separator < 0) return ModelIdentity(vendor: '', model: id);
    return ModelIdentity(
      vendor: id.substring(0, separator).trim(),
      model: id.substring(separator + 1).trim(),
    );
  }

  /// Whether the id carried a non-empty `<vendor>/` prefix.
  bool get hasVendor => vendor.isNotEmpty;

  /// Human-readable model name: `:` removed, `-` and `_` rendered as spaces.
  String get displayName => model
      .replaceAll(':', '')
      .replaceAll('-', ' ')
      .replaceAll('_', ' ')
      .trim();
}

class AiModel {
  final String id;
  final String name;
  final String provider;

  /// Vendor parsed from the namespaced [id] (`<vendor>/<model>`), or `''`
  /// when the id carries no vendor prefix.
  final String vendor;
  final String? contextLength;

  /// Prompt price per token as quoted by the provider listing, if any.
  final String? pricing;

  /// Completion price per token as quoted by the provider listing, if any.
  final String? completionPricing;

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
    this.vendor = '',
    this.contextLength,
    this.pricing,
    this.completionPricing,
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
    final pricingMap = data['pricing'] as Map?;
    String? pricing = pricingMap?['prompt'] as String?;
    String? completionPricing = pricingMap?['completion'] as String?;

    id ??= 'unknown';
    final identity = ModelIdentity.parse(id);

    name ??= identity.displayName;

    if (provider == null || provider.isEmpty) {
      // OpenRouter's /models response has no `providers` map: each id is
      // namespaced as `<vendor>/<model>` (e.g. `anthropic/claude-3.5-sonnet`),
      // so the vendor prefix is the model's real provider. Keep `Unknown`
      // only when nothing is derivable.
      provider = identity.hasVendor ? identity.vendor : 'Unknown';
    }

    return AiModel(
      id: id,
      name: name,
      provider: provider,
      vendor: identity.vendor,
      contextLength: contextLength,
      pricing: pricing,
      completionPricing: completionPricing,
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

  /// Builds a model from a bare id using the same canonical [ModelIdentity]
  /// parse as [AiModel.fromOpenRouter], so both paths agree on vendor and name.
  factory AiModel.fromId(String id) {
    final identity = ModelIdentity.parse(id);
    return AiModel(
      id: id,
      name: identity.displayName,
      provider: identity.hasVendor ? identity.vendor : 'Unknown',
      vendor: identity.vendor,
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
        _httpClient = NoRedirectHttpClient(httpClient ?? http.Client()),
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
      if(!isAllowedEndpoint(requestBaseUrl,ollama:activeProvider==LlmProvider.ollama,localService:activeProvider==LlmProvider.custom)) {
        return Result.failure('Insecure or invalid provider endpoint');
      }
      switch (activeProvider) {
        case LlmProvider.ollama:
          return await _fetchOllamaModels(requestBaseUrl);
        case LlmProvider.openAI:
          return await _fetchOpenAIModels(requestBaseUrl);
        case LlmProvider.openRouter:
          return await _fetchOpenRouterModels(requestBaseUrl);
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
    Map<String, String>? headers,
    void Function(List<AiModel> models)? onParsed,
  }) async {
    final request = http.Request('GET', Uri.parse(url));
    if (headers != null) request.headers.addAll(headers);
    final response = await _httpClient.send(request);
    // Bound the body (#3764): a hostile or broken provider must not be able
    // to buffer an unbounded response.
    final bodyResult = await readBoundedBody(
      response,
      chunkTimeout: Timeouts.apiCall,
      deadline: Timeouts.apiCall * 2,
    );

    if (response.statusCode != 200) {
      final message =
          'Failed to fetch $providerName models: HTTP ${response.statusCode}';
      _logger.w(message);
      return Result.failure(message, errorKind: classifyResultError(message));
    }
    if (bodyResult.isFailure) {
      _logger.w('Unusable $providerName models response: ${bodyResult.error}');
      return Result.failure(
        bodyResult.error,
        errorKind: bodyResult.errorKind,
      );
    }

    try {
      final decoded = json.decode(bodyResult.data!);
      final models = decoded is Map<String, dynamic> ? decoded[listKey] : null;
      if (models is! List) {
        final message =
            'Malformed $providerName models response: missing "$listKey" list';
        _logger.w(message);
        return Result.failure(message,
            errorKind: ResultErrorKind.malformedResponse);
      }
      final parsed = models.map(parse).toList();
      onParsed?.call(parsed);
      return Result.success(parsed);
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
      onParsed: _registerListedPricing,
      headers: {
        if (_apiKey.isNotEmpty)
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
      onParsed: _registerLocalModels,
    );
  }

  /// Feeds the provider listing into the shared [TokenPricingResolver]
  /// (#2424) so recorded usage is billed at the listed per-model rate
  /// instead of the flat global fallback.
  ///
  /// Listings may quote sentinel prices (`-1` for a dynamic router) or
  /// `NaN`; registering those would make the record cost negative or
  /// non-finite and permanently poison the usage aggregates, so such a
  /// model is skipped and keeps fallback pricing instead.
  void _registerListedPricing(List<AiModel> models) {
    for (final model in models) {
      final inputPerToken = double.tryParse(model.pricing ?? '');
      if (inputPerToken == null ||
          !inputPerToken.isFinite ||
          inputPerToken < 0) {
        continue;
      }
      final outputPerToken =
          double.tryParse(model.completionPricing ?? '') ?? inputPerToken;
      if (!outputPerToken.isFinite || outputPerToken < 0) continue;
      TokenPricingResolver.instance.registerModel(
        model.id,
        TokenPricingConfig.fromPerMillionTokens(
          inputPrice: inputPerToken * 1000000,
          outputPrice: outputPerToken * 1000000,
        ),
      );
    }
  }

  /// Local inference costs the student nothing (#2424), even when the
  /// provider id is not passed at record time.
  void _registerLocalModels(List<AiModel> models) {
    for (final model in models) {
      TokenPricingResolver.instance.registerLocalModel(model.id);
    }
  }

  Future<Result<List<AiModel>>> _fetchOpenAIModels(String requestBaseUrl) {
    return _requestModels(
      url: '$requestBaseUrl/models',
      providerName: 'OpenAI',
      listKey: 'data',
      parse: AiModel.fromOpenAI,
      headers: {
        // Keyless local custom endpoints need no Authorization (#1030).
        if (_apiKey.isNotEmpty)
          if (_apiKey.isNotEmpty)
        'Authorization': '${ApiConfig.bearerAuth}$_apiKey',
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
