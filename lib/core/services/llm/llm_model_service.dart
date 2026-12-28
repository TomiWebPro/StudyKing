import 'dart:convert';
import 'package:flutter/widgets.dart' show Locale;
import 'package:http/http.dart' as http;
import '../../../core/config/locale_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/bounded_body_stream.dart';
import '../../../core/utils/logger.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'llm_provider_profile.dart';
import '../../../core/utils/no_redirect_http_client.dart';
import '../../../core/utils/string_extensions.dart';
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

  /// Provider-reported vision support when the catalog exposes model
  /// modalities, or null when the listing carries no capability metadata.
  final bool? supportsVision;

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
    this.supportsVision,
    this.isChatCapable = true,
  });

  static bool? _parseSupportsVision(dynamic data) {
    if (data is! Map) return null;
    final modalities = data['modalities'];
    if (modalities is Map) {
      final input = modalities['input'];
      if (input is List) {
        return input.any((m) => m.toString().toLowerCase().startsWith('image'));
      }
    }
    final architecture = data['architecture'];
    if (architecture is Map) {
      final inputModalities = architecture['input_modalities'];
      if (inputModalities is List) {
        return inputModalities
            .any((m) => m.toString().toLowerCase().startsWith('image'));
      }
      final modality = architecture['modality'];
      if (modality is String && modality.isNotEmpty) {
        final inputSide = modality.split('->').first.toLowerCase();
        return inputSide.contains('image');
      }
    }
    return null;
  }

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
    // Parse defensively (#1425): one malformed record (numeric pricing,
    // non-map provider values, non-string id, ...) must never abort the
    // whole catalog, so no field is read with a hard cast.
    final map = data is Map ? data : const <dynamic, dynamic>{};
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
    final pricing = _parsePricing(map['pricing']);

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
      supportsVision: _parseSupportsVision(map),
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

  static double? _parsePriceValue(dynamic raw) {
    final value = raw is num
        ? raw.toDouble()
        : raw is String
            ? double.tryParse(raw)
            : null;
    // Reject provider sentinels (-1 = dynamic routing) and NaN/infinity:
    // registering them would poison the permanent usage aggregates (#2424).
    if (value == null || !value.isFinite || value < 0) return null;
    return value;
  }

  /// Parses an OpenAI-compatible listing's nested `cost.text.{input,output}`
  /// price map (USD per million tokens) into per-token pricing.
  ///
  /// Null unless both input and output prices are valid: a half-known price
  /// would bill the unknown half as free.
  static TokenPricingConfig? _parseOpenAICompatiblePricing(dynamic raw) {
    if (raw is! Map) return null;
    final text = raw['text'];
    if (text is! Map) return null;
    final input = text['input'];
    final output = text['output'];
    final inputPrice = input is Map ? _parsePriceValue(input['price']) : null;
    final outputPrice = output is Map ? _parsePriceValue(output['price']) : null;
    if (inputPrice == null || outputPrice == null) return null;
    final cache = text['cache_read'];
    final cachePrice = cache is Map ? _parsePriceValue(cache['price']) : null;
    return TokenPricingConfig(
      inputCostPerToken: inputPrice / 1000000,
      outputCostPerToken: outputPrice / 1000000,
      cachedInputCostPerToken: (cachePrice ?? inputPrice) / 1000000,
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

  /// Parses an OpenAI-compatible `/models` entry into an [AiModel].
  factory AiModel.fromOpenAICompatible(
    dynamic data, {
    String provider = 'OpenAI',
  }) {
    final id = data['id'] as String? ?? 'unknown';
    final rawName = (data['name'] as String?)?.trim();
    final name = (rawName != null && rawName.isNotEmpty)
        ? rawName
        : id.replaceAll('-', ' ').replaceAll('_', ' ');
    final limit = data['limit'] as Map?;
    final contextLength = limit?['context']?.toString();
    final pricing = _parseOpenAICompatiblePricing(data['cost']);
    return AiModel(
      id: id,
      name: name,
      provider: provider,
      contextLength: contextLength,
      pricing: pricing,
      supportsVision: _parseSupportsVision(data),
      isChatCapable: isChatCapableId(id),
    );
  }

  factory AiModel.fromOpenAI(dynamic data) =>
      AiModel.fromOpenAICompatible(data, provider: 'OpenAI');

  factory AiModel.fromOpenCodeGo(dynamic data) =>
      AiModel.fromOpenAICompatible(data, provider: 'OpenCode Go');

  /// Custom OpenAI-compatible endpoints are labelled `Custom`, not `OpenAI`:
  /// the gateway is the user's own host, and showing OpenAI mislabels it in
  /// the model picker exactly when the custom key is in use (#1427).
  factory AiModel.fromCustom(dynamic data) =>
      AiModel.fromOpenAICompatible(data, provider: 'Custom');
}

/// Registers every model's catalog price in [TokenPricingConfig], the single
/// table the usage meter, the task portal and the preparation caps read (#393).
///
/// Call this with the listing the app actually fetched: a configured model is
/// then billed at its real rate instead of the meter's default fallback, so a
/// cheap and a flagship model no longer cost the same for equal tokens.
/// Models without a published price keep the documented default, except
/// local (Ollama) models: inference on the student's own hardware costs
/// nothing, so they register at the free rate (#2424).
/// Returns the number of models registered.
int registerCatalogPricing(Iterable<AiModel> models) {
  var registered = 0;
  for (final model in models) {
    final pricing = model.pricing;
    if (pricing != null && !pricing.isFiniteAndNonNegative) continue;
    if (pricing == null) {
      if (model.provider == 'Ollama') {
        TokenPricingConfig.registerModelPricing(
          model.id,
          (_) => TokenPricingConfig.free,
        );
        registered++;
      }
      continue;
    }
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
        if (model.pricing != null &&
            model.pricing!.isFiniteAndNonNegative)
          model.id: model.pricing!,
    });
  }
  return registered;
}

class ModelListingService {
  /// Failure messages callers may surface to the user verbatim; they are
  /// constants so UI code can map them to localized text without matching
  /// on duplicated string literals.
  static const String baseUrlRequiredError =
      'Base URL required for custom provider';
  static const String insecureEndpointError =
      'Insecure or invalid provider endpoint';

  final String _apiKey;
  final String _baseUrl;
  final http.Client _httpClient;
  final Duration _requestTimeout;
  final LlmProvider? _provider;
  bool _disposed = false;
  final String _localeName;
  static final Logger _logger = const Logger('ModelListingService');

  ModelListingService({
    required String apiKey,
    String baseUrl = '',
    http.Client? httpClient,
    Duration requestTimeout = Timeouts.apiCall,
    LlmProvider? provider,
    String localeName = 'en',
  })  : _apiKey = apiKey,
        _baseUrl = baseUrl,
        _httpClient = NoRedirectHttpClient(httpClient ?? http.Client()),
        _requestTimeout = requestTimeout,
        _provider = provider,
        _localeName = localeName;

  AppLocalizations get _l10n =>
      lookupAppLocalizations(AppLocale.fromLocale(Locale(_localeName)).locale);

  /// Closes the underlying [http.Client] and releases its connection pool
  /// (#1421). Idempotent: [fetchAvailableModels] disposes the client when the
  /// listing ends, and callers dispose again from their timeout handler so an
  /// abandoned request is actually aborted.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _httpClient.close();
  }

  Future<Result<List<AiModel>>> fetchAvailableModels({LlmProvider? provider}) async {
    final activeProvider = provider ?? _provider ?? LlmProvider.openRouter;
    final profile = activeProvider.profile;
    // A custom provider without an explicit base URL has nowhere safe to
    // send the request: fail without performing any HTTP call so the custom
    // key is never transmitted to another provider's host.
    if (profile.requiresExplicitBaseUrl && _baseUrl.trim().isEmpty) {
      dispose();
      return Result.failure(baseUrlRequiredError);
    }
    // Resolve once so the URL validated by the guard below is exactly the
    // URL requested. Base URLs are normalized here (trailing slashes
    // stripped via LlmProviderProfile.normalizeBaseUrl), so endpoints
    // appended below never produce a double slash (#1426).
    final requestBaseUrl = profile.normalizeBaseUrl(_baseUrl);
    try {
      if (!profile.isEndpointAllowed(requestBaseUrl)) {
        return Result.failure(insecureEndpointError);
      }
      final result = await _requestModels(
        url: '$requestBaseUrl${profile.modelsPath}',
        providerName: profile.modelListProviderName,
        listKey: profile.modelsListKey,
        parse: profile.parseModel,
        filter: profile.filterModel,
        headers: profile.buildModelsHeaders(apiKey: _apiKey),
      );
      // Local inference costs the student nothing (#2424), even when the
      // provider id is not passed at record time.
      if (activeProvider == LlmProvider.ollama && result.isSuccess) {
        for (final model in result.data!) {
          TokenPricingConfig.registerLocalModel(model.id);
        }
      }
      return result;
    } catch (e) {
      _logger.w('Error fetching models', e);
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    } finally {
      // Every outcome (success, guard rejection, error) releases the client;
      // on timeout the caller's dispose aborts the still-pending request.
      dispose();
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
    final request = http.Request('GET', Uri.parse(url));
    if (headers != null) request.headers.addAll(headers);
    final response = await _httpClient.send(request).timeout(_requestTimeout);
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
      final filtered = filter == null ? models : models.where(filter);
      final parsed = <AiModel>[];
      for (final model in filtered) {
        // Skip one malformed record instead of losing the whole catalog
        // (#1425); valid records around it are still returned.
        if (model is! Map) {
          _logger.w('Skipping malformed $providerName model record: $model');
          continue;
        }
        try {
          parsed.add(parse(model));
        } catch (e) {
          _logger.w('Skipping malformed $providerName model record: $e');
        }
      }
      return Result.success(parsed);
    } catch (e) {
      _logger.w('Malformed $providerName models response', e);
      return Result.failure('Malformed $providerName models response: $e',
          errorKind: ResultErrorKind.malformedResponse);
    }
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
