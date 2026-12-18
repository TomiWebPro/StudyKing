import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/logger.dart';
import 'llm_provider_profile.dart';

class AiModel {
  final String id;
  final String name;
  final String provider;
  final String? contextLength;
  final String? pricing;
  final bool? supportsVision;

  const AiModel({
    required this.id,
    required this.name,
    required this.provider,
    this.contextLength,
    this.pricing,
    this.supportsVision,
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
      supportsVision: _parseSupportsVision(data),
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
    final cost = data['cost'] as Map?;
    final textCost = cost?['text'] as Map?;
    final inputCost = textCost?['input'] as Map?;
    final pricing = inputCost?['price']?.toString();
    return AiModel(
      id: id,
      name: name,
      provider: provider,
      contextLength: contextLength,
      pricing: pricing,
      supportsVision: _parseSupportsVision(data),
    );
  }

  factory AiModel.fromOpenAI(dynamic data) =>
      AiModel.fromOpenAICompatible(data, provider: 'OpenAI');

  factory AiModel.fromOpenCodeGo(dynamic data) =>
      AiModel.fromOpenAICompatible(data, provider: 'OpenCode Go');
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

  Future<Result<List<AiModel>>> fetchAvailableModels({LlmProvider? provider}) async {
    final activeProvider = provider ?? _provider ?? LlmProvider.openRouter;
    final profile = activeProvider.profile;
    // A custom provider without an explicit base URL has nowhere safe to
    // send the request: fail without performing any HTTP call so the custom
    // key is never transmitted to another provider's host.
    if (profile.requiresExplicitBaseUrl && _baseUrl.trim().isEmpty) {
      return Result.failure('Base URL required for custom provider');
    }
    // Resolve once so the URL validated by the guard below is exactly the
    // URL requested.
    final requestBaseUrl = profile.normalizeBaseUrl(_baseUrl);
    try {
      if (!isAllowedEndpoint(requestBaseUrl, ollama: profile.allowsLocalHttp)) {
        return Result.failure('Insecure or invalid provider endpoint');
      }
      return await _requestModels(
        url: '$requestBaseUrl${profile.modelsPath}',
        providerName: profile.modelListProviderName,
        listKey: profile.modelsListKey,
        parse: profile.parseModel,
        filter: profile.filterModel,
        headers: profile.buildModelsHeaders(apiKey: _apiKey),
      );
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
