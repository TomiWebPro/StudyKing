import 'dart:convert';
import 'package:flutter/widgets.dart' show Locale;
import 'package:http/http.dart' as http;
import '../../../core/config/locale_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/bounded_body_stream.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/no_redirect_http_client.dart';
import '../../../core/utils/string_extensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'llm_chat_service.dart';
import 'model_pricing_store.dart';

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

  /// Catalog price per token published by the provider listing, or null
  /// when it published none (the usage meter then falls back to its own
  /// documented default table).
  final TokenPricingConfig? pricing;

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
    final pricing = _parsePricing(data['pricing']);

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
      isChatCapable: isChatCapableId(id),
    );
  }

  /// Parses the listing's `pricing` map (OpenRouter reports USD per token as
  /// strings, e.g. `{"prompt": "0.000003", "completion": "0.000015"}`) into
  /// the shared per-token config.
  ///
  /// Null when either the prompt or the completion price is missing or
  /// malformed: registering a half-known price would bill the unknown half
  /// as free, which is worse than the meter's documented default fallback.
  /// A missing cached-input price falls back to the prompt price so cached
  /// input is never billed below fresh input.
  static TokenPricingConfig? _parsePricing(dynamic raw) {
    if (raw is! Map) return null;
    final prompt = double.tryParse('${raw['prompt']}');
    final completion = double.tryParse('${raw['completion']}');
    if (prompt == null || completion == null) return null;
    final cacheRead = double.tryParse('${raw['input_cache_read']}');
    return TokenPricingConfig(
      inputCostPerToken: prompt,
      outputCostPerToken: completion,
      cachedInputCostPerToken: cacheRead ?? prompt,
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

/// Registers every model's catalog price in [TokenPricingConfig], the single
/// table the usage meter, the task portal and the preparation caps read (#393).
///
/// Call this with the listing the app actually fetched: a configured model is
/// then billed at its real rate instead of the meter's default fallback, so a
/// cheap and a flagship model no longer cost the same for equal tokens.
/// Models without a published price keep the documented default.
/// Returns the number of models registered.
int registerCatalogPricing(Iterable<AiModel> models) {
  var registered = 0;
  for (final model in models) {
    final pricing = model.pricing;
    if (pricing == null) continue;
    TokenPricingConfig.registerModelPricing(model.id, (_) => pricing);
    registered++;
  }
  return registered;
}

/// [registerCatalogPricing] plus persistence: remembers the learned prices in
/// [ModelPricingStore] so a restart does not forget them (#393).
///
/// Returns the number of models registered in the in-memory table. A failed
/// persist only logs: the current process still prices correctly.
Future<int> learnCatalogPricing(Iterable<AiModel> models) async {
  final registered = registerCatalogPricing(models);
  if (registered > 0) {
    await ModelPricingStore.save({
      for (final model in models)
        if (model.pricing != null) model.id: model.pricing!,
    });
  }
  return registered;
}

class ModelListingService {
  final String _apiKey;
  final String _baseUrl;
  final http.Client _httpClient;
  final LlmProvider? _provider;
  final String _localeName;
  static final Logger _logger = const Logger('ModelListingService');

  ModelListingService({
    required String apiKey,
    String baseUrl = '',
    http.Client? httpClient,
    LlmProvider? provider,
    String localeName = 'en',
  })  : _apiKey = apiKey,
        _baseUrl = baseUrl,
        _httpClient = NoRedirectHttpClient(httpClient ?? http.Client()),
        _provider = provider,
        _localeName = localeName;

  AppLocalizations get _l10n =>
      lookupAppLocalizations(AppLocale.fromLocale(Locale(_localeName)).locale);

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
      return Result.failure(_l10n.llmBaseUrlRequired);
    }
    // Resolve once so the URL validated by the guard below is exactly the
    // URL every _fetch*Models path requests.
    final requestBaseUrl = _requestBaseUrl(activeProvider);
    try {
      if(!isAllowedEndpoint(requestBaseUrl,ollama:activeProvider==LlmProvider.ollama,localService:activeProvider==LlmProvider.custom)) {
        return Result.failure(_l10n.llmInsecureEndpoint);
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
      return Result.success(models.map(parse).toList());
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
    );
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
