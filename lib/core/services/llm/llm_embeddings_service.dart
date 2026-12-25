import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/no_redirect_http_client.dart';
import '../llm_usage_meter.dart';
import '../prep_budget.dart' show PrepCategory;
import 'llm_chat_service.dart' show LlmProvider;

/// Creates embedding vectors for text through the configured LLM provider.
///
/// Embedding spend is recorded on the app-wide [LlmUsageMeter] under
/// [PrepCategory.embeddings] whenever the provider reports prompt tokens, and
/// every request is bounded by a timeout, so a hung provider can neither hang
/// the caller nor make prep spend invisible (#1830, #2438).
///
/// **Intentionally not constructed in production yet.** Nothing in `lib/`
/// builds this service: the knowledge base stores chunk text only and
/// `SourceRepository.searchChunks` is substring-based, so there is no vector
/// index or semantic-search consumer to spend embedding tokens on. When the
/// retrieval pipeline lands, instantiate it from a Riverpod provider that
/// calls [dispose] from `ref.onDispose`, pass the shared [LlmUsageMeter], and
/// drive it from knowledge-base ingestion. Until then its absence is
/// deliberate, not an oversight (see #2438).
class EmbeddingService {
  final String apiKey;
  final String baseUrl;
  final LlmProvider provider;
  final http.Client _httpClient;

  /// Whether [_httpClient] was created by this service and must therefore be
  /// closed by [dispose], rather than injected (and owned) by the caller.
  final bool _ownsHttpClient;

  /// Meter that records embedding prompt tokens, or null when the caller does
  /// not meter embedding spend.
  final LlmUsageMeter? _usageMeter;

  /// Upper bound on a single embeddings request. A provider that accepts the
  /// connection but never responds must not hang the caller forever.
  final Duration _requestTimeout;

  static final Logger _logger = const Logger('EmbeddingService');

  EmbeddingService({
    required this.apiKey,
    this.baseUrl = '',
    this.provider = LlmProvider.openRouter,
    Duration requestTimeout = Timeouts.apiCall,
    LlmUsageMeter? usageMeter,
    http.Client? httpClient,
    // Test seam: lets a test exercise the internally-created-client branch
    // (which closes on dispose) with a fake instead of a real client.
    http.Client Function()? httpClientFactory,
  })  : _requestTimeout = requestTimeout,
        _usageMeter = usageMeter,
        _httpClient = NoRedirectHttpClient(
          httpClient ?? httpClientFactory?.call() ?? http.Client(),
        ),
        _ownsHttpClient = httpClient == null;

  String get _embeddingsUrl {
    switch (provider) {
      case LlmProvider.openRouter:
        final url = baseUrl.isNotEmpty ? baseUrl : ApiConfig.openRouterBaseUrlString;
        return '$url/embeddings';
      case LlmProvider.ollama:
        final url = baseUrl.isNotEmpty ? baseUrl : ApiConfig.ollamaDefaultUrl;
        return '$url/api/embeddings';
      case LlmProvider.openAI:
        final url = baseUrl.isNotEmpty ? baseUrl : ApiConfig.openAIDefaultUrl;
        return '$url/embeddings';
      case LlmProvider.custom:
        // No safe default exists for a custom endpoint: never substitute
        // another provider's host, which would leak the custom key (#985).
        // embed() fails closed on an empty custom base URL before this.
        return '$baseUrl/embeddings';
    }
  }

  Map<String, String> get _headers {
    switch (provider) {
      case LlmProvider.openRouter:
        return {
          'Content-Type': 'application/json',
          if (apiKey.isNotEmpty)
            'Authorization': '${ApiConfig.bearerAuth}$apiKey',
          'HTTP-Referer': 'StudyKing',
        };
      case LlmProvider.ollama:
        return {'Content-Type': 'application/json'};
      case LlmProvider.openAI:
        return {
          'Content-Type': 'application/json',
          if (apiKey.isNotEmpty)
            'Authorization': '${ApiConfig.bearerAuth}$apiKey',
        };
      case LlmProvider.custom:
        return {
          'Content-Type': 'application/json',
          // Keyless local custom endpoints need no Authorization (#1030).
          if (apiKey.isNotEmpty)
            'Authorization': '${ApiConfig.bearerAuth}$apiKey',
        };
    }
  }

  /// Closes the HTTP client when this service created it. A caller-injected
  /// client stays owned (and closed) by its caller, so shared clients are
  /// never closed out from under them.
  void dispose() {
    if (_ownsHttpClient) _httpClient.close();
  }

  Future<Result<List<double>>> embed({
    required String text,
    required String modelId,
  }) async {
    try {
      // A custom provider without a base URL has no endpoint of its own: the
      // old fallback substituted api.openai.com while still sending the
      // custom provider's key, disclosing that credential to a third party
      // (#1923). Fail closed instead, mirroring
      // ModelListingService.fetchAvailableModels.
      if (provider == LlmProvider.custom && baseUrl.trim().isEmpty) {
        return Result.failure('Base URL required for custom provider');
      }
      if(!isAllowedEndpoint(_embeddingsUrl,ollama:provider==LlmProvider.ollama,localService:provider==LlmProvider.custom)){
        return Result.failure('Insecure or invalid provider endpoint');
      }
      final response = await _httpClient.post(
        Uri.parse(_embeddingsUrl),
        headers: _headers,
        body: jsonEncode({
          'model': modelId,
          // Ollama's legacy /api/embeddings endpoint expects the text
          // under "prompt"; OpenAI-compatible APIs use "input".
          if (provider == LlmProvider.ollama)
            'prompt': text
          else
            'input': text,
        }),
      ).timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final embedding = _extractEmbedding(data);
        if (embedding == null) {
          return Result.failure(
            'Embedding API Error: unrecognized response shape',
          );
        }
        if (embedding.isEmpty) {
          return Result.failure(
            'Embedding API Error: empty embedding vector',
          );
        }
        _recordUsage(data, modelId);
        return Result.success(embedding);
      }
      return Result.failure('Embedding API Error: ${response.statusCode}');
    } on TimeoutException catch (e) {
      _logger.w('Embedding request timed out after $_requestTimeout', e);
      return Result.failure('Embedding request timed out');
    } catch (e) {
      _logger.w('Embedding error', e);
      return Result.failure(e.toString());
    }
  }

  /// Records the provider-reported prompt tokens on the usage meter so
  /// embedding spend accrues to [PrepCategory.embeddings]. Providers that do
  /// not report usage (e.g. Ollama's legacy endpoint) record nothing rather
  /// than inventing a token count.
  void _recordUsage(dynamic body, String modelId) {
    final meter = _usageMeter;
    if (meter == null || body is! Map) return;
    final usage = body['usage'];
    if (usage is! Map) return;
    final promptTokens = (usage['prompt_tokens'] as num?)?.toInt();
    if (promptTokens == null || promptTokens <= 0) return;
    meter.recordUsage(
      id: 'embedding_${DateTime.now().microsecondsSinceEpoch}',
      feature: PrepCategory.embeddings.taskTypeKey,
      modelId: modelId,
      inputTokens: promptTokens,
      outputTokens: 0,
      taskType: PrepCategory.embeddings.taskTypeKey,
    );
  }

  /// Parses the embedding vector from the provider-specific response
  /// shapes: OpenAI-compatible (`data[0].embedding`), Ollama legacy
  /// (`embedding`), and Ollama newer (`embeddings[0]`).
  List<double>? _extractEmbedding(dynamic body) {
    if (body is! Map) return null;

    final dataList = body['data'] as List?;
    if (dataList != null && dataList.isNotEmpty) {
      final first = dataList.first;
      if (first is Map) {
        final embedding = first['embedding'] as List?;
        if (embedding != null) return _toDoubleList(embedding);
      }
    }

    final direct = body['embedding'] as List?;
    if (direct != null) return _toDoubleList(direct);

    final batch = body['embeddings'] as List?;
    if (batch != null && batch.isNotEmpty) {
      final first = batch.first;
      if (first is List) return _toDoubleList(first);
    }

    return null;
  }

  List<double>? _toDoubleList(List values) {
    try {
      return values.map((e) => (e as num).toDouble()).toList();
    } catch (e) {
      _logger.w('Failed to convert embedding values', e);
      return null;
    }
  }
}
