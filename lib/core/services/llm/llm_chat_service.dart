import 'package:studyking/core/services/secure_api_key_service.dart';
import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../core/constants/app_constants.dart';
import '../../errors/result.dart';
import '../conversation_memory.dart';
export '../conversation_memory.dart' show ConversationMemory;
import '../llm_task_manager.dart';
import '../llm_usage_meter.dart' show LlmUsageMeter;
import '../../../features/settings/data/models/settings_model.dart' show UsageRecord;
import 'llm_response_cache.dart' show LlmResponseCache;
import 'model_router.dart' show LlmTaskType;

enum LlmProvider { openRouter, ollama, openAI, custom }

class LlmConfiguration {
  final LlmProvider provider;
  final String _inlineKey;
  final ApiCredential? credential;
  String get apiKey=>credential?.reveal()??_inlineKey;
  @override
  String toString()=>'LlmConfiguration(provider: $provider, credentials: redacted)';
  final String baseUrl;
  final String model;
  final Duration? requestTimeout;

  // Backup provider fields (B4: provider fallback/failover)
  final LlmProvider? backupProvider;
  final String? _inlineBackup;
  final ApiCredential? backupCredential;
  String? get backupApiKey=>backupCredential?.reveal()??_inlineBackup;
  final String? backupBaseUrl;
  final String? backupModel;

  final void Function(int inputTokens, int outputTokens, String model)? onTokenUsage;

  const LlmConfiguration({
    required this.provider,
    String apiKey='',
    this.credential,
    this.backupCredential,
    this.baseUrl = '',
    this.model = '',
    this.requestTimeout,
    this.backupProvider,
    String? backupApiKey,
    this.backupBaseUrl,
    this.backupModel,
    this.onTokenUsage,
  }):_inlineKey=apiKey,_inlineBackup=backupApiKey;

  bool get hasBackup =>
      backupProvider != null &&
      (backupProvider == LlmProvider.ollama ||
          backupApiKey?.isNotEmpty == true);

  LlmConfiguration copyWithBackup({
    LlmProvider? backupProvider,
    String? backupApiKey,
    String? backupBaseUrl,
    String? backupModel,
  }) {
    return LlmConfiguration(
      provider: provider,
      apiKey: _inlineKey,
      credential:credential,
      baseUrl: baseUrl,
      model: model,
      requestTimeout: requestTimeout,
      backupProvider: backupProvider ?? this.backupProvider,
      backupApiKey: backupApiKey ?? _inlineBackup,
      backupCredential:backupApiKey==null?backupCredential:null,
      backupBaseUrl: backupBaseUrl ?? this.backupBaseUrl,
      backupModel: backupModel ?? this.backupModel,
      onTokenUsage: onTokenUsage,
    );
  }
}

/// Configuration for retry-with-backoff behaviour on transient LLM errors.
///
/// Vision-next-term §2.1 (harness rules):
/// > "Flaky-network resilient: retry with backoff, timeout per step,
/// > CHECK: PASS/FAIL style verdict per scenario."
///
/// When a transient error (5xx, timeout, `SocketException`) is detected by
/// [LlmService], the transport retries the **same** provider with exponential
/// backoff before optionally falling over to a backup provider (B4). This
/// prevents a single transient blip from burning backup-provider budget or
/// failing the entire turn.
class LlmRetryConfig {
  /// Default maximum retry attempts (not counting the initial call).
  /// Matches the issue's solidification criteria: "max 3 attempts".
  static const int defaultMaxAttempts = 3;

  /// Default initial backoff delay (1 second → 2s → 4s with multiplier 2.0).
  static const Duration defaultInitialDelay = Duration(seconds: 1);

  /// Default multiplier for exponential backoff.
  static const double defaultMultiplier = 2.0;

  /// Maximum number of retry attempts on transient errors.
  final int maxAttempts;

  /// Initial backoff delay before the first retry.
  final Duration initialDelay;

  /// Multiplier applied to the delay after each retry.
  final double multiplier;

  const LlmRetryConfig({
    this.maxAttempts = defaultMaxAttempts,
    this.initialDelay = defaultInitialDelay,
    this.multiplier = defaultMultiplier,
  });
}

class TokenBucket {
  final int _capacity;
  final Duration _refillInterval;
  int _tokens;
  DateTime _lastRefill;

  TokenBucket({
    required int capacity,
    required Duration refillInterval,
  })  : _capacity = capacity,
        _refillInterval = refillInterval,
        _tokens = capacity,
        _lastRefill = DateTime.now();

  bool tryConsume(int count) {
    _refill();
    if (_tokens >= count) {
      _tokens -= count;
      return true;
    }
    return false;
  }

  void _refill() {
    final elapsed = DateTime.now().difference(_lastRefill);
    final tokensToAdd = elapsed.inMilliseconds ~/ _refillInterval.inMilliseconds;
    if (tokensToAdd > 0) {
      _tokens = (_tokens + tokensToAdd).clamp(0, _capacity);
      _lastRefill = DateTime.now();
    }
  }
}

class _ProviderHttpError implements Exception {
  final int statusCode;
  final String message;

  const _ProviderHttpError(this.statusCode, this.message);

  @override
  String toString() => message;
}

/// Outcome of one cancellable line read from a provider SSE stream.
class _StreamLineRead {
  /// The next line, or null when the source stream ended.
  final String? line;

  /// True when the task's cancel signal won the race. The caller must stop
  /// reading and tear the stream down.
  final bool cancelled;

  const _StreamLineRead.line(String line) : this._(line, false);
  const _StreamLineRead.done() : this._(null, false);
  const _StreamLineRead.cancelled() : this._(null, true);

  const _StreamLineRead._(this.line, this.cancelled);
}

class LlmService {
  static final Logger _logger = const Logger('LlmService');
  static String defaultSystemPromptForLocale(String localeName) {
    return lookupAppLocalizations(Locale(localeName)).aiDefaultSystemPrompt;
  }

  final LlmConfiguration config;
  final http.Client _httpClient;
  final LlmTaskManager? _taskManager;
  final LlmUsageMeter? _usageMeter;
  final LlmResponseCache? _cache;
  final LlmRetryConfig _retryConfig;

  /// Mutable, post-construction hook for consumers (e.g. ConversationManager)
  /// to receive actual API-returned input + output token counts on every LLM
  /// call — including streaming turns where the provider returns usage data in
  /// the final SSE chunk. Replaces the previous `chars/4` heuristic that
  /// `ConversationManager` used for its per-session `totalTokensUsed`.
  ///
  /// Invoked from [_recordCompletion], which every provider path
  /// (streaming + non-streaming) converges on, so the callback fires exactly
  /// once per completed LLM call. When the provider does not return usage
  /// data, the estimated counts from [_estimateInputTokens] /
  /// `content.length ~/ 4` are passed instead — still more accurate than the
  /// previous approach of always using `chars/4` on the assembled response.
  void Function(int inputTokens, int outputTokens, String model)? onTokenUsage;

  /// Client-side throttling: minimum 500ms between calls (B3)
  final Stopwatch _callClock = Stopwatch()..start();
  Duration _nextCallAt = Duration.zero;
  static const Duration _minCallInterval = Duration(milliseconds: 500);

  /// Per-user token-bucket rate limiter (B3 enhancement)
  static final Map<String, TokenBucket> _userBuckets = {};
  String _studentId = '';

  void setStudentId(String id) {
    _studentId = id;
    if (id.isNotEmpty && !_userBuckets.containsKey(id)) {
      _userBuckets[id] = TokenBucket(
        capacity: 20,
        refillInterval: const Duration(seconds: 1),
      );
    }
  }

  /// Returns true if the last throttle call had to wait (i.e., it was active)
  bool _lastThrottleWasActive = false;

  bool get wasThrottleActive => _lastThrottleWasActive;

  LlmService({
    required this.config,
    http.Client? httpClient,
    LlmTaskManager? taskManager,
    LlmUsageMeter? usageMeter,
    LlmResponseCache? cache,
    LlmRetryConfig? retryConfig,
  }) : _httpClient = httpClient ?? http.Client(),
       _taskManager = taskManager,
       _usageMeter = usageMeter,
       _cache = cache,
       _retryConfig = retryConfig ?? const LlmRetryConfig();

  String _baseUrl(String defaultUrl) {
    final url=config.baseUrl.isEmpty?defaultUrl:config.baseUrl;
    if(!isAllowedEndpoint(url,ollama:config.provider==LlmProvider.ollama)){
      throw const FormatException('Insecure or invalid provider endpoint');
    }
    return url.replaceFirst(RegExp(r'/+$'),'');
  }

  String get _openRouterUrl => _baseUrl(
        ApiConfig.forEnvironment(BuildConfig.environment).openRouterBaseUrl.toString(),
      );

  Duration get _requestTimeout =>
      config.requestTimeout ??
      ApiConfig.forEnvironment(BuildConfig.environment).openRouterRequestTimeout;

  /// Status code to typed error mapping (B2)
  static String _errorForStatusCode(int code, String providerName) {
    return switch (code) {
      401 => 'API key is invalid or expired. Update in Settings.',
      403 => 'Access forbidden. Check your API key permissions.',
      404 => 'Model not found. Check model name in Settings.',
      429 => 'Too many requests. Wait and try again.',
      500 || 502 || 503 => '$providerName server error (HTTP $code). Try again later or switch providers.',
      _ => '$providerName API Error (HTTP $code)',
    };
  }

  /// Enforce minimum interval between calls (B3) using token-bucket per-user
  Future<void> _throttle() async {
    final now = _callClock.elapsed;
    final startAt = now >= _nextCallAt ? now : _nextCallAt;
    _nextCallAt = startAt + _minCallInterval;
    _lastThrottleWasActive = startAt > now;
    if (_lastThrottleWasActive) {
      await Future<void>.delayed(startAt - now);
    }
    if (_studentId.isNotEmpty) {
      final bucket = _userBuckets[_studentId];
      if (bucket != null) {
        if (!bucket.tryConsume(1)) {
          _lastThrottleWasActive = true;
          await Future.delayed(const Duration(milliseconds: 200));
        }
      }
    }
  }

  /// Classifies whether an error string represents a transient error that is
  /// worth retrying (5xx, timeout, connection failure).
  /// Extracted from the inline checks that previously lived in
  /// [_streamWithFallback] and [_callWithFallback] (B5 retry-with-backoff).
  static bool _isTransientError(String errorStr) {
    return RegExp(r'\bHTTP 5\d{2}\b').hasMatch(errorStr) ||
        errorStr.contains('TimeoutException') ||
        errorStr.contains('timed out') ||
        errorStr.contains('ConnectionFailedError') ||
        errorStr.contains('SocketException') ||
        errorStr.contains('ClientException');
  }

  /// Computes the exponential backoff delay for the [retryIndex]-th retry
  /// (0-based). With defaults [LlmRetryConfig.defaultInitialDelay] of 1s and
  /// [LlmRetryConfig.defaultMultiplier] of 2.0: 1s → 2s → 4s.
  Duration _computeBackoffDelay(int retryIndex) {
    var ms = _retryConfig.initialDelay.inMilliseconds;
    for (var i = 0; i < retryIndex; i++) {
      ms = (ms * _retryConfig.multiplier).round();
    }
    return Duration(milliseconds: ms);
  }

  /// Reads the next line from [iterator], waking early when [cancelSignal]
  /// completes so a portal Cancel aborts the HTTP stream instead of letting
  /// it run to completion.
  ///
  /// Source-stream errors are rethrown (matching `await for` semantics);
  /// cancellation only takes effect while the read itself is still pending.
  static Future<_StreamLineRead> _nextLineOrCancel(
    StreamIterator<String> iterator,
    Future<void>? cancelSignal,
  ) async {
    var readDone = false;
    bool? moved;
    Object? moveError;
    StackTrace? moveStack;
    await Future.any<void>([
      iterator.moveNext().then<void>(
        (value) {
          readDone = true;
          moved = value;
        },
        onError: (Object error, StackTrace stack) {
          readDone = true;
          moveError = error;
          moveStack = stack;
        },
      ),
      if (cancelSignal != null) cancelSignal.then<void>((_) {}),
    ]);
    if (moveError != null) {
      Error.throwWithStackTrace(moveError!, moveStack ?? StackTrace.current);
    }
    if (readDone) {
      if (moved == true) return _StreamLineRead.line(iterator.current);
      return const _StreamLineRead.done();
    }
    return const _StreamLineRead.cancelled();
  }

  /// Attempt streaming with a backup provider if primary fails (B4)
  /// Also retries the primary with exponential backoff on transient errors (B5).
  Stream<String> _streamWithFallback({
    required String message,
    required String modelId,
    required String systemPrompt,
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    required Stream<String> Function({
      required String message,
      required String modelId,
      required String systemPrompt,
      ConversationMemory? memory,
      List<Map<String, String>>? history,
      String feature,
      String? taskType,
      String? sessionId,
    })
    primaryStream,
    void Function()? onFallback,
  }) async* {
    var retryCount = 0;
    var hasEmitted = false;

    while (true) {
      try {
        // NOTE: `yield*` forwards inner-stream errors to the listener rather than
        // re-throwing them in this generator's body, so the surrounding try/catch
        // would never see them. Consuming via `await for` routes errors through
        // the body where failover can handle them.
        await for (final chunk in primaryStream(
          message: message,
          modelId: modelId,
          systemPrompt: systemPrompt,
          memory: memory,
          history: history,
          feature: feature,
          taskType: taskType,
          sessionId: sessionId,
        )) {
          yield chunk;
          hasEmitted = true;
        }
        // Stream completed successfully — exit the retry loop.
        return;
      } catch (e) {
        final errorStr = e.toString();
        final isTransient = e is _ProviderHttpError
            ? e.statusCode >= 500 && e.statusCode <= 599
            : _isTransientError(errorStr);

        // Non-transient errors (auth, quota, model-not-found) are not retried.
        if (!isTransient) {
          _logger.w('Non-transient streaming error: $errorStr');
          rethrow;
        }

        // Once we have emitted any chunks, we cannot safely retry because
        // re-subscribing would duplicate content to the listener.
        if (hasEmitted) {
          _logger.w(
            'Transient error after partial stream response ($errorStr) — '
            'cannot retry without duplicating content.',
          );
          rethrow;
        }

        // Exhausted all retry attempts — fail over to backup.
        if (retryCount >= _retryConfig.maxAttempts) {
          _logger.w(
            'Exhausted ${_retryConfig.maxAttempts} retry attempts with '
            'transient error: $errorStr. Failing over to backup if available.',
          );
          if (config.hasBackup) {
            onFallback?.call();
            yield '\n\n[Primary provider failed after retries. Trying backup provider...]\n\n';
            yield* _streamBackup(
              message: message,
              modelId: config.backupModel ?? modelId,
              systemPrompt: systemPrompt,
              memory: memory,
              history: history,
              feature: feature,
              taskType: taskType,
              sessionId: sessionId,
            );
            return;
          }
          rethrow;
        }

        // Backoff delay before the next retry attempt.
        final delay = _computeBackoffDelay(retryCount);
        _logger.d(
          'Retrying stream after transient error (retry ${retryCount + 1}/${_retryConfig.maxAttempts}, '
          'delay: ${delay.inMilliseconds}ms, error: $errorStr)',
        );
        await Future.delayed(delay);
        retryCount++;
      }
    }
  }

  Stream<String> _streamBackup({
    required String message,
    required String modelId,
    required String systemPrompt,
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    final backupConfig = LlmConfiguration(
      provider: config.backupProvider!,
      apiKey: config.backupApiKey ?? '',
      baseUrl: config.backupBaseUrl ?? '',
      model: config.backupModel ?? modelId,
      requestTimeout: config.requestTimeout,
      onTokenUsage: config.onTokenUsage,
    );
    final backupService = LlmService(
      config: backupConfig,
      httpClient: _httpClient,
      taskManager: _taskManager,
      usageMeter: _usageMeter,
      cache: _cache,
      retryConfig: _retryConfig,
    );
    // Propagate the per-session token-usage callback so fallback calls are
    // also reflected in ConversationManager.totalTokensUsed.
    backupService.onTokenUsage = onTokenUsage;
    backupService.setStudentId(_studentId);
    yield* backupService.chatStream(
      message: message,
      modelId: modelId,
      systemPrompt: systemPrompt,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
    );
  }

  /// Non-streaming fallback (B4) with retry-with-backoff (B5).
  ///
  /// Retries the primary provider on transient errors (5xx, timeout,
  /// SocketException) with exponential backoff before falling over to
  /// the backup provider. Non-transient errors (auth, quota) are returned
  /// immediately without retry or failover.
  Future<Result<String>> _callWithFallback({
    required String message,
    required String modelId,
    required String systemPrompt,
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    required Future<Result<String>> Function({
      required String message,
      required String modelId,
      required String systemPrompt,
      ConversationMemory? memory,
      List<Map<String, String>>? history,
      String feature,
      String? taskType,
      String? sessionId,
      String? imageDataUrl,
    })
    primaryCall,
    void Function()? onFallback,
  }) async {
    Result<String> result;
    var retryCount = 0;

    // Retry loop: attempt the primary call, retry on transient errors.
    while (true) {
      try {
        result = await primaryCall(
          message: message,
          modelId: modelId,
          systemPrompt: systemPrompt,
          memory: memory,
          history: history,
          feature: feature,
          taskType: taskType,
          sessionId: sessionId,
          imageDataUrl: imageDataUrl,
        );
      } catch (e) {
        // Convert thrown exceptions (e.g. TimeoutException, SocketException)
        // to Result.failure for uniform retry / failover handling.
        result = Result.failure(e.toString());
      }

      // Success — return immediately.
      if (result.isSuccess) {
        return result;
      }

      final errorStr = result.error ?? '';

      // Non-transient errors (401, 403, 404, 429, model not found, etc.)
      // are not retried and not failed over.
      if (!_isTransientError(errorStr)) {
        _logger.w('Non-transient LLM error, no retry: $errorStr');
        return result;
      }

      // Transient error — check if we can retry.
      if (retryCount >= _retryConfig.maxAttempts) {
        // All retries exhausted — fail over to backup if available.
        _logger.w(
          'Exhausted ${_retryConfig.maxAttempts} retry attempts with '
          'transient error: $errorStr. Failing over to backup if available.',
        );
        if (config.hasBackup) {
          onFallback?.call();
          final backupConfig = LlmConfiguration(
            provider: config.backupProvider!,
            apiKey: config.backupApiKey ?? '',
            baseUrl: config.backupBaseUrl ?? '',
            model: config.backupModel ?? modelId,
            requestTimeout: config.requestTimeout,
            onTokenUsage: config.onTokenUsage,
          );
          final backupService = LlmService(
            config: backupConfig,
            httpClient: _httpClient,
            taskManager: _taskManager,
            usageMeter: _usageMeter,
            cache: _cache,
            retryConfig: _retryConfig,
          );
          // Propagate the per-session token-usage callback for the fallback call.
          backupService.onTokenUsage = onTokenUsage;
          backupService.setStudentId(_studentId);
          if (imageDataUrl != null && imageDataUrl.isNotEmpty) {
            return await backupService.chatWithImage(
              message: message,
              modelId: config.backupModel ?? modelId,
              imageDataUrl: imageDataUrl,
              systemPrompt: systemPrompt,
              memory: memory,
              history: history,
              feature: '$feature (fallback)',
              taskType: taskType,
              sessionId: sessionId,
            );
          }
          return await backupService.chat(
            message: message,
            modelId: config.backupModel ?? modelId,
            systemPrompt: systemPrompt,
            memory: memory,
            history: history,
            feature: '$feature (fallback)',
            taskType: taskType,
            sessionId: sessionId,
          );
        }
        // No backup — return the failure.
        return result;
      }

      // Backoff delay before the next retry attempt.
      final delay = _computeBackoffDelay(retryCount);
      _logger.d(
        'Retrying LLM call after transient error (retry ${retryCount + 1}/${_retryConfig.maxAttempts}, '
        'delay: ${delay.inMilliseconds}ms, error: $errorStr)',
      );
      await Future.delayed(delay);
      retryCount++;
    }
  }

  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) {
    return _chat(
      message: message,
      modelId: modelId,
      systemPrompt: systemPrompt,
      localeName: localeName,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
    );
  }

  /// Multimodal variant of [chat] that attaches an image to the user turn.
  ///
  /// [imageDataUrl] must be either an `http(s)` URL or a `data:<mime>;base64,…`
  /// URL. OpenRouter/OpenAI receive an `image_url` content part and Ollama
  /// receives an `images` entry, so the model actually sees the student's
  /// work instead of a base64 blob in the prompt text (vision mandate in
  /// `agent_must_read.md` §16-23).
  Future<Result<String>> chatWithImage({
    required String message,
    required String modelId,
    required String imageDataUrl,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) {
    return _chat(
      message: message,
      modelId: modelId,
      systemPrompt: systemPrompt,
      localeName: localeName,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
      imageDataUrl: imageDataUrl,
    );
  }

  Future<Result<String>> _chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
  }) async {
    // Keyless local providers (Ollama) need no API key: _callOllama sends
    // no Authorization header, so the fail-fast below applies only to cloud
    // providers (agent_must_read.md local-first + offline support;
    // dry-run scenario_new_user_learn_chemistry step 3).
    if (config.apiKey.isEmpty && config.provider != LlmProvider.ollama) {
      return Result.failure('API key is empty');
    }
    if (modelId.isEmpty) {
      return Result.failure(
        'No model selected. Please go to Settings and select an AI model.',
      );
    }

    final effectiveSystemPrompt =
        systemPrompt ?? defaultSystemPromptForLocale(localeName);
    final cacheMessage = _cacheInput(message, memory, history, imageDataUrl);

    final cached = _cache?.get(modelId, effectiveSystemPrompt, cacheMessage);
    if (cached != null) {
      _logger.w('Cache hit for feature=$feature, model=$modelId');
      return Result.success(cached);
    }

    bool usedBackup = false;
    final result = await _callWithFallback(
      message: message,
      modelId: modelId,
      systemPrompt: effectiveSystemPrompt,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
      imageDataUrl: imageDataUrl,
      onFallback: () => usedBackup = true,
      primaryCall:
          ({
            required String message,
            required String modelId,
            required String systemPrompt,
            ConversationMemory? memory,
            List<Map<String, String>>? history,
            String feature = 'general',
            String? taskType,
            String? sessionId,
            String? imageDataUrl,
          }) async {
            switch (config.provider) {
              case LlmProvider.openRouter:
                return await _callOpenRouter(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                  imageDataUrl: imageDataUrl,
                );
              case LlmProvider.ollama:
                return await _callOllama(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                  imageDataUrl: imageDataUrl,
                );
              case LlmProvider.openAI:
                return await _callOpenAI(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                  imageDataUrl: imageDataUrl,
                );
              case LlmProvider.custom:
                return await _callOpenAI(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                  imageDataUrl: imageDataUrl,
                );
            }
          },
    );

    // Cache only responses produced by the primary provider under the
    // primary model id. A fallback response is already cached by the
    // backup service under the backup model id; caching it here would
    // attribute the backup's answer to the primary model.
    if (result.isSuccess && !usedBackup) {
      final ttl = _cache?.ttlForFeature(feature) ?? const Duration(minutes: 10);
      _cache?.set(
        modelId,
        effectiveSystemPrompt,
        cacheMessage,
        result.data!,
        ttl: ttl,
      );
    }

    return result;
  }

  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    // Mirrors chat(): keyless local providers (Ollama) stay usable without
    // a key; cloud providers still surface the setup prompt.
    if (config.apiKey.isEmpty && config.provider != LlmProvider.ollama) {
      yield 'API key not configured. Please set up an API key in Settings to use AI features.';
      return;
    }
    if (modelId.isEmpty) {
      yield 'No model selected. Please go to Settings and select an AI model.';
      return;
    }

    final effectiveSystemPrompt =
        systemPrompt ?? defaultSystemPromptForLocale(localeName);

    final cacheMessage = _cacheInput(message, memory, history, null);
    final cached = _cache?.get(modelId, effectiveSystemPrompt, cacheMessage);
    if (cached != null) {
      _logger.w('Cache hit (stream) for feature=$feature, model=$modelId');
      yield cached;
      return;
    }

    final fullContent = StringBuffer();
    var usedBackup = false;
    await for (final chunk in _streamWithFallback(
      message: message,
      modelId: modelId,
      systemPrompt: effectiveSystemPrompt,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
      onFallback: () => usedBackup = true,
      primaryStream:
          ({
            required String message,
            required String modelId,
            required String systemPrompt,
            ConversationMemory? memory,
            List<Map<String, String>>? history,
            String feature = 'general',
            String? taskType,
            String? sessionId,
          }) {
            switch (config.provider) {
              case LlmProvider.openRouter:
                return _streamOpenRouter(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                );
              case LlmProvider.ollama:
                return _streamOllama(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                );
              case LlmProvider.openAI:
                return _streamOpenAI(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                );
              case LlmProvider.custom:
                return _streamOpenAI(
                  message,
                  modelId,
                  systemPrompt,
                  memory: memory,
                  history: history,
                  feature: feature,
                  taskType: taskType,
                  sessionId: sessionId,
                );
            }
          },
    )) {
      fullContent.write(chunk);
      yield chunk;
    }
    if (fullContent.isNotEmpty && !usedBackup) {
      final ttl = _cache?.ttlForFeature(feature) ?? const Duration(minutes: 10);
      _cache?.set(
        modelId,
        effectiveSystemPrompt,
        cacheMessage,
        fullContent.toString(),
        ttl: ttl,
      );
    }
  }

  String _cacheInput(
    String message,
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String? imageDataUrl,
  ) {
    return jsonEncode([
      config.provider.name,
      config.baseUrl,
      sha256.convert(utf8.encode(config.apiKey)).toString(),
      _studentId,
      message,
      memory == null
          ? history
          : ConversationMemory.fromConversationMessages(memory.getHistory()),
      imageDataUrl == null || imageDataUrl.isEmpty
          ? null
          : sha256.convert(utf8.encode(imageDataUrl)).toString(),
    ]);
  }

  List<Map<String, dynamic>> _buildMessages({
    required String message,
    required String systemPrompt,
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String? imageDataUrl,
  }) {
    final messages = <Map<String, dynamic>>[];
    messages.add({'role': 'system', 'content': systemPrompt});

    if (memory != null) {
      messages.addAll(
        ConversationMemory.fromConversationMessages(memory.getHistory()),
      );
    } else if (history != null) {
      messages.addAll(history);
    }

    if (imageDataUrl == null || imageDataUrl.isEmpty) {
      messages.add({'role': 'user', 'content': message});
    } else {
      // OpenAI-compatible multimodal content: the model receives the actual
      // pixels, not a base64 blob embedded in the text prompt.
      messages.add({
        'role': 'user',
        'content': [
          {'type': 'text', 'text': message},
          {
            'type': 'image_url',
            'image_url': {'url': imageDataUrl},
          },
        ],
      });
    }
    return messages;
  }

  /// Extracts the base64 payload from a `data:<mime>;base64,…` URL.
  ///
  /// Returns `null` for remote URLs and malformed data URLs, so Ollama only
  /// receives inline images it can actually decode.
  static String? _inlineBase64FromDataUrl(String? dataUrl) {
    if (dataUrl == null || !dataUrl.startsWith('data:')) return null;
    const marker = ';base64,';
    final markerIndex = dataUrl.indexOf(marker);
    if (markerIndex < 0) return null;
    final encoded = dataUrl.substring(markerIndex + marker.length);
    return encoded.isEmpty ? null : encoded;
  }

  void _initTask(String taskId) {
    if (taskId.isNotEmpty) {
      _taskManager?.startTask(taskId);
    }
  }

  void _completeTask(
    String taskId, {
    int tokensUsed = 0,
    int inputTokens = 0,
    int outputTokens = 0,
    double estimatedCost = 0.0,
  }) {
    if (taskId.isEmpty) return;
    final totalTokens = tokensUsed > 0 ? tokensUsed : (inputTokens + outputTokens);
    final cost = estimatedCost > 0
        ? estimatedCost
        : UsageRecord.calculateTotalCost(inputTokens, outputTokens, 0);
    _taskManager?.completeTask(
      taskId,
      tokensUsed: totalTokens,
      estimatedCost: cost,
    );
  }

  /// Finalizes a task and records usage, computing the estimated cost from the
  /// model's pricing so the LLM task-manager portal shows accurate totals.
  ///
  /// [_completeTask] is a no-op when the row already reached a terminal
  /// status (e.g. the portal cancelled it mid-request), so a late provider
  /// response can never flip a `cancelled` row back to `done` — while the
  /// usage below is still metered exactly once per call site.
  void _recordCompletion({
    required String taskId,
    required String feature,
    required String modelId,
    required int inputTokens,
    required int outputTokens,
    int? tokensUsed,
    String? taskType,
    String? sessionId,
  }) {
    _completeTask(
      taskId,
      tokensUsed: tokensUsed ?? (inputTokens + outputTokens),
      inputTokens: inputTokens,
      outputTokens: outputTokens,
    );
    _recordUsageOnly(
      taskId: taskId,
      feature: feature,
      modelId: modelId,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      taskType: taskType,
      sessionId: sessionId,
    );
  }

  /// Meters token usage and notifies listeners without touching the task row.
  /// Used when a stream is abandoned after emitting content (the consumer
  /// cancelled mid-stream) so the spent tokens are still recorded exactly
  /// once while the row keeps the status set by the parallel cancel.
  void _recordUsageOnly({
    required String taskId,
    required String feature,
    required String modelId,
    required int inputTokens,
    required int outputTokens,
    String? taskType,
    String? sessionId,
  }) {
    _usageMeter?.recordUsage(
      id: taskId.isNotEmpty
          ? taskId
          : 'usage_${DateTime.now().millisecondsSinceEpoch}',
      feature: feature,
      modelId: modelId,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
      sessionId: sessionId,
    );
    // Notify consumers with the actual API-returned (or estimated) token
    // counts. Every provider path — streaming and non-streaming — converges
    // here, so this single call site replaces the per-path chars/4 heuristic
    // that ConversationManager previously used for its per-session
    // totalTokensUsed counter.
    // (Vision Next-Term thesis §0: students must see where tokens go.)
    config.onTokenUsage?.call(inputTokens, outputTokens, modelId);
    onTokenUsage?.call(inputTokens, outputTokens, modelId);
  }

  void _failTask(String taskId, String error) {
    if (taskId.isNotEmpty) {
      _taskManager?.failTask(taskId, error);
    }
  }

  Future<Result<String>> _callOpenRouter(
    String message,
    String modelId,
    String systemPrompt, {
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
  }) async {
    final taskId =
        _taskManager?.createTask(
          feature: feature,
          modelId: modelId,
          taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
          sessionId: sessionId,
        ) ??
        '';
    _initTask(taskId);
    try {
      await _throttle();
      final url = _openRouterUrl;
      final messages = _buildMessages(
        message: message,
        systemPrompt: systemPrompt,
        memory: memory,
        history: history,
        imageDataUrl: imageDataUrl,
      );
      final response = await _httpClient
          .post(
            Uri.parse('$url/chat/completions'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': '${ApiConfig.bearerAuth}${config.apiKey}',
              'HTTP-Referer': BuildConfig.appName,
            },
            body: jsonEncode({'model': modelId, 'messages': messages}),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final content = data['choices'][0]['message']['content'] as String;
        _trackUsage(
          data,
          modelId,
          feature,
          taskId: taskId,
          taskType: taskType,
          sessionId: sessionId,
        );
        return Result.success(content);
      }
      final errorMsg = _errorForStatusCode(response.statusCode, 'OpenRouter');
      _failTask(taskId, errorMsg);
      return Result.failure(errorMsg);
    } catch (e) {
      _logger.w('LLM provider request failed', e);
      _failTask(taskId, e.toString());
      rethrow;
    }
  }

  Stream<String> _streamOpenRouter(
    String message,
    String modelId,
    String systemPrompt, {
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    final taskId =
        _taskManager?.createTask(
          feature: feature,
          modelId: modelId,
          taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
          sessionId: sessionId,
        ) ??
        '';
    _initTask(taskId);
    // Portal Cancel resolves this future via LlmTaskManager.cancelTask. The
    // line loop below races it against the HTTP stream so cancellation
    // aborts the request instead of letting it run to completion.
    final cancelSignal = taskId.isEmpty
        ? null
        : _taskManager?.registerCancelCompleter(taskId)?.future;
    await _throttle();
    final url = _openRouterUrl;
    final messages = _buildMessages(
      message: message,
      systemPrompt: systemPrompt,
      memory: memory,
      history: history,
    );

    final request = http.Request('POST', Uri.parse('$url/chat/completions'));
    request.headers.addAll({
      'Content-Type': 'application/json',
      'Authorization': '${ApiConfig.bearerAuth}${config.apiKey}',
      'HTTP-Referer': BuildConfig.appName,
    });
    request.body = jsonEncode({
      'model': modelId,
      'messages': messages,
      'stream': true,
      'stream_options': {'include_usage': true},
    });

    StreamIterator<String>? lineIterator;
    var recorded = false;
    var failed = false;
    String fullContent = '';
    Map<String, dynamic>? lastUsage;
    try {
      final streamedResponse = await _httpClient
          .send(request)
          .timeout(_requestTimeout);
      if (streamedResponse.statusCode != 200) {
        final errorMsg = _errorForStatusCode(
          streamedResponse.statusCode,
          'OpenRouter',
        );
        await streamedResponse.stream.listen(null).cancel();
        throw _ProviderHttpError(streamedResponse.statusCode, errorMsg);
      }
      final lines = streamedResponse.stream
          .timeout(_requestTimeout)
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      lineIterator = StreamIterator<String>(lines);
      final iterator = lineIterator;
      while (true) {
        final read = await _nextLineOrCancel(iterator, cancelSignal);
        if (read.cancelled) {
          // Portal Cancel won: abort the HTTP stream promptly. The usage
          // below is still recorded (the row itself is already `cancelled`,
          // so completing it is a no-op thanks to the terminal-status guard).
          try {
            await iterator.cancel();
          } catch (e) {
            _logger.w('Failed to cancel OpenRouter stream after task cancel', e);
          }
          break;
        }
        final line = read.line;
        if (line == null) break;
        if (line.startsWith('data: ')) {
          final dataStr = line.substring(6);
          if (dataStr == '[DONE]') break;
          try {
            final data = jsonDecode(dataStr) as Map<String, dynamic>;
            final usage = data['usage'] as Map<String, dynamic>?;
            if (usage != null) {
              lastUsage = usage;
            }
            final choice = data['choices']?[0];
            if (choice != null) {
              final delta = choice['delta'] as Map<String, dynamic>?;
              final content = delta?['content'] as String?;
              if (content != null && content.isNotEmpty) {
                fullContent += content;
                yield content;
              }
            }
          } catch (e) {
            _logger.w('Failed to parse SSE response: $e');
          }
        }
      }
      int inputTokens;
      int outputTokens;
      if (lastUsage != null) {
        inputTokens = lastUsage['prompt_tokens'] as int? ?? 0;
        outputTokens = lastUsage['completion_tokens'] as int? ?? 0;
      } else {
        inputTokens = _estimateInputTokens(message, systemPrompt);
        outputTokens = fullContent.length ~/ 4;
      }
      _recordCompletion(
        taskId: taskId,
        feature: feature,
        modelId: modelId,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        taskType: taskType,
        sessionId: sessionId,
      );
      recorded = true;
    } catch (e) {
      failed = true;
      _failTask(taskId, e.toString());
      rethrow;
    } finally {
      if (lineIterator != null) {
        try {
          await lineIterator.cancel();
        } catch (e) {
          _logger.w('Failed to tear down OpenRouter stream subscription', e);
        }
      }
      if (!recorded && !failed && fullContent.isNotEmpty) {
        // The consumer abandoned the stream after emitting content (e.g. the
        // agent loop broke on a complete tool call), so the completion record
        // above never ran. Meter the spent tokens here while leaving the row
        // for the cancelTask call below.
        _recordUsageOnly(
          taskId: taskId,
          feature: feature,
          modelId: modelId,
          inputTokens: _estimateInputTokens(message, systemPrompt),
          outputTokens: fullContent.length ~/ 4,
          taskType: taskType,
          sessionId: sessionId,
        );
      }
      if (taskId.isNotEmpty) _taskManager?.cancelTask(taskId);
    }
  }

  Future<Result<String>> _callOllama(
    String message,
    String modelId,
    String systemPrompt, {
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
  }) async {
    final taskId =
        _taskManager?.createTask(
          feature: feature,
          modelId: modelId,
          taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
          sessionId: sessionId,
        ) ??
        '';
    _initTask(taskId);
    try {
      await _throttle();
      final baseUrl = _baseUrl(ApiConfig.ollamaDefaultUrl);
      final ollamaMessages = <Map<String, dynamic>>[
        {'role': 'system', 'content': systemPrompt},
      ];
      if (memory != null) {
        ollamaMessages.addAll(
          ConversationMemory.fromConversationMessages(memory.getHistory()),
        );
      } else if (history != null) {
        ollamaMessages.addAll(history);
      }
      final userMessage = <String, dynamic>{'role': 'user', 'content': message};
      // Ollama expects raw base64 in an `images` array on the message rather
      // than OpenAI-style `image_url` content parts.
      final inlineImage = _inlineBase64FromDataUrl(imageDataUrl);
      if (inlineImage != null) {
        userMessage['images'] = [inlineImage];
      }
      ollamaMessages.add(userMessage);

      final response = await _httpClient
          .post(
            Uri.parse('$baseUrl/api/chat'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'model': modelId,
              'messages': ollamaMessages,
              'stream': false,
            }),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final content = data['message']['content'] as String;
        final inputTokens =
            data['prompt_eval_count'] as int? ??
            _estimateInputTokens(message, systemPrompt);
        final outputTokens = data['eval_count'] as int? ?? content.length ~/ 4;
        _recordCompletion(
          taskId: taskId,
          feature: feature,
          modelId: modelId,
          inputTokens: inputTokens,
          outputTokens: outputTokens,
          taskType: taskType,
          sessionId: sessionId,
        );
        return Result.success(content);
      }
      final errorMsg = _errorForStatusCode(response.statusCode, 'Ollama');
      _failTask(taskId, errorMsg);
      return Result.failure(errorMsg);
    } catch (e) {
      _logger.w('LLM provider request failed', e);
      _failTask(taskId, e.toString());
      rethrow;
    }
  }

  Stream<String> _streamOllama(
    String message,
    String modelId,
    String systemPrompt, {
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    final taskId =
        _taskManager?.createTask(
          feature: feature,
          modelId: modelId,
          taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
          sessionId: sessionId,
        ) ??
        '';
    _initTask(taskId);
    // Portal Cancel resolves this future via LlmTaskManager.cancelTask. The
    // line loop below races it against the HTTP stream so cancellation
    // aborts the request instead of letting it run to completion.
    final cancelSignal = taskId.isEmpty
        ? null
        : _taskManager?.registerCancelCompleter(taskId)?.future;
    await _throttle();
    final baseUrl = _baseUrl(ApiConfig.ollamaDefaultUrl);
    final ollamaMessages = <Map<String, String>>[
      {'role': 'system', 'content': systemPrompt},
    ];
    if (memory != null) {
      ollamaMessages.addAll(
        ConversationMemory.fromConversationMessages(memory.getHistory()),
      );
    } else if (history != null) {
      ollamaMessages.addAll(history);
    }
    ollamaMessages.add({'role': 'user', 'content': message});

    final request = http.Request('POST', Uri.parse('$baseUrl/api/chat'));
    request.headers['Content-Type'] = 'application/json';
    request.body = jsonEncode({
      'model': modelId,
      'messages': ollamaMessages,
      'stream': true,
    });

    StreamIterator<String>? lineIterator;
    var recorded = false;
    var failed = false;
    String fullContent = '';
    Map<String, dynamic>? lastUsage;
    int? promptEvalCount;
    int? evalCount;
    try {
      final streamedResponse = await _httpClient
          .send(request)
          .timeout(_requestTimeout);
      if (streamedResponse.statusCode != 200) {
        final errorMsg = _errorForStatusCode(
          streamedResponse.statusCode,
          'Ollama',
        );
        await streamedResponse.stream.listen(null).cancel();
        throw _ProviderHttpError(streamedResponse.statusCode, errorMsg);
      }
      final lines = streamedResponse.stream
          .timeout(_requestTimeout)
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      lineIterator = StreamIterator<String>(lines);
      final iterator = lineIterator;
      while (true) {
        final read = await _nextLineOrCancel(iterator, cancelSignal);
        if (read.cancelled) {
          // Portal Cancel won: abort the HTTP stream promptly. The usage
          // below is still recorded (the row itself is already `cancelled`,
          // so completing it is a no-op thanks to the terminal-status guard).
          try {
            await iterator.cancel();
          } catch (e) {
            _logger.w('Failed to cancel Ollama stream after task cancel', e);
          }
          break;
        }
        final line = read.line;
        if (line == null) break;
        if (line.trim().isEmpty) continue;
        try {
          final data = jsonDecode(line) as Map<String, dynamic>;
          final usage = data['usage'] as Map<String, dynamic>?;
          if (usage != null) {
            lastUsage = usage;
          }
          final done = data['done'] as bool? ?? false;
          if (done) {
            promptEvalCount = data['prompt_eval_count'] as int?;
            evalCount = data['eval_count'] as int?;
          }
          final content = data['message']?['content'] as String?;
          if (content != null && content.isNotEmpty) {
            fullContent += content;
            yield content;
          }
          if (done) break;
        } catch (e) {
          _logger.w('Failed to parse Ollama response: $e');
        }
      }
      int inputTokens;
      int outputTokens;
      if (lastUsage != null) {
        inputTokens = lastUsage['prompt_tokens'] as int? ?? 0;
        outputTokens = lastUsage['completion_tokens'] as int? ?? 0;
      } else {
        inputTokens =
            promptEvalCount ?? _estimateInputTokens(message, systemPrompt);
        outputTokens = evalCount ?? fullContent.length ~/ 4;
      }
      _recordCompletion(
        taskId: taskId,
        feature: feature,
        modelId: modelId,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        taskType: taskType,
        sessionId: sessionId,
      );
      recorded = true;
    } catch (e) {
      failed = true;
      _failTask(taskId, e.toString());
      rethrow;
    } finally {
      if (lineIterator != null) {
        try {
          await lineIterator.cancel();
        } catch (e) {
          _logger.w('Failed to tear down Ollama stream subscription', e);
        }
      }
      if (!recorded && !failed && fullContent.isNotEmpty) {
        // The consumer abandoned the stream after emitting content (e.g. the
        // agent loop broke on a complete tool call), so the completion record
        // above never ran. Meter the spent tokens here while leaving the row
        // for the cancelTask call below.
        _recordUsageOnly(
          taskId: taskId,
          feature: feature,
          modelId: modelId,
          inputTokens: _estimateInputTokens(message, systemPrompt),
          outputTokens: fullContent.length ~/ 4,
          taskType: taskType,
          sessionId: sessionId,
        );
      }
      if (taskId.isNotEmpty) _taskManager?.cancelTask(taskId);
    }
  }

  Future<Result<String>> _callOpenAI(
    String message,
    String modelId,
    String systemPrompt, {
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
  }) async {
    final taskId =
        _taskManager?.createTask(
          feature: feature,
          modelId: modelId,
          taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
          sessionId: sessionId,
        ) ??
        '';
    _initTask(taskId);
    try {
      await _throttle();
      final baseUrl = _baseUrl(ApiConfig.openAIDefaultUrl);
      final messages = _buildMessages(
        message: message,
        systemPrompt: systemPrompt,
        memory: memory,
        history: history,
        imageDataUrl: imageDataUrl,
      );
      final response = await _httpClient
          .post(
            Uri.parse('$baseUrl/chat/completions'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': '${ApiConfig.bearerAuth}${config.apiKey}',
            },
            body: jsonEncode({'model': modelId, 'messages': messages}),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final content = data['choices'][0]['message']['content'] as String;
        _trackUsage(
          data,
          modelId,
          feature,
          taskId: taskId,
          taskType: taskType,
          sessionId: sessionId,
        );
        return Result.success(content);
      }
      final errorMsg = _errorForStatusCode(response.statusCode, 'OpenAI');
      _failTask(taskId, errorMsg);
      return Result.failure(errorMsg);
    } catch (e) {
      _logger.w('LLM provider request failed', e);
      _failTask(taskId, e.toString());
      rethrow;
    }
  }

  Stream<String> _streamOpenAI(
    String message,
    String modelId,
    String systemPrompt, {
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    final taskId =
        _taskManager?.createTask(
          feature: feature,
          modelId: modelId,
          taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
          sessionId: sessionId,
        ) ??
        '';
    _initTask(taskId);
    // Portal Cancel resolves this future via LlmTaskManager.cancelTask. The
    // line loop below races it against the HTTP stream so cancellation
    // aborts the request instead of letting it run to completion.
    final cancelSignal = taskId.isEmpty
        ? null
        : _taskManager?.registerCancelCompleter(taskId)?.future;
    await _throttle();
    final baseUrl = _baseUrl(ApiConfig.openAIDefaultUrl);
    final messages = _buildMessages(
      message: message,
      systemPrompt: systemPrompt,
      memory: memory,
      history: history,
    );

    final request = http.Request(
      'POST',
      Uri.parse('$baseUrl/chat/completions'),
    );
    request.headers.addAll({
      'Content-Type': 'application/json',
      'Authorization': '${ApiConfig.bearerAuth}${config.apiKey}',
    });
    request.body = jsonEncode({
      'model': modelId,
      'messages': messages,
      'stream': true,
      'stream_options': {'include_usage': true},
    });

    StreamIterator<String>? lineIterator;
    var recorded = false;
    var failed = false;
    String fullContent = '';
    Map<String, dynamic>? lastUsage;
    try {
      final streamedResponse = await _httpClient
          .send(request)
          .timeout(_requestTimeout);
      if (streamedResponse.statusCode != 200) {
        final errorMsg = _errorForStatusCode(
          streamedResponse.statusCode,
          'OpenAI',
        );
        await streamedResponse.stream.listen(null).cancel();
        throw _ProviderHttpError(streamedResponse.statusCode, errorMsg);
      }
      final lines = streamedResponse.stream
          .timeout(_requestTimeout)
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      lineIterator = StreamIterator<String>(lines);
      final iterator = lineIterator;
      while (true) {
        final read = await _nextLineOrCancel(iterator, cancelSignal);
        if (read.cancelled) {
          // Portal Cancel won: abort the HTTP stream promptly. The usage
          // below is still recorded (the row itself is already `cancelled`,
          // so completing it is a no-op thanks to the terminal-status guard).
          try {
            await iterator.cancel();
          } catch (e) {
            _logger.w('Failed to cancel OpenAI stream after task cancel', e);
          }
          break;
        }
        final line = read.line;
        if (line == null) break;
        if (line.startsWith('data: ')) {
          final dataStr = line.substring(6);
          if (dataStr == '[DONE]') break;
          try {
            final data = jsonDecode(dataStr) as Map<String, dynamic>;
            final usage = data['usage'] as Map<String, dynamic>?;
            if (usage != null) {
              lastUsage = usage;
            }
            final choice = data['choices']?[0];
            if (choice != null) {
              final delta = choice['delta'] as Map<String, dynamic>?;
              final content = delta?['content'] as String?;
              if (content != null && content.isNotEmpty) {
                fullContent += content;
                yield content;
              }
            }
          } catch (e) {
            _logger.w('Failed to parse SSE response: $e');
          }
        }
      }
      int inputTokens;
      int outputTokens;
      if (lastUsage != null) {
        inputTokens = lastUsage['prompt_tokens'] as int? ?? 0;
        outputTokens = lastUsage['completion_tokens'] as int? ?? 0;
      } else {
        inputTokens = _estimateInputTokens(message, systemPrompt);
        outputTokens = fullContent.length ~/ 4;
      }
      _recordCompletion(
        taskId: taskId,
        feature: feature,
        modelId: modelId,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        taskType: taskType,
        sessionId: sessionId,
      );
      recorded = true;
    } catch (e) {
      failed = true;
      _failTask(taskId, e.toString());
      rethrow;
    } finally {
      if (lineIterator != null) {
        try {
          await lineIterator.cancel();
        } catch (e) {
          _logger.w('Failed to tear down OpenAI stream subscription', e);
        }
      }
      if (!recorded && !failed && fullContent.isNotEmpty) {
        // The consumer abandoned the stream after emitting content (e.g. the
        // agent loop broke on a complete tool call), so the completion record
        // above never ran. Meter the spent tokens here while leaving the row
        // for the cancelTask call below.
        _recordUsageOnly(
          taskId: taskId,
          feature: feature,
          modelId: modelId,
          inputTokens: _estimateInputTokens(message, systemPrompt),
          outputTokens: fullContent.length ~/ 4,
          taskType: taskType,
          sessionId: sessionId,
        );
      }
      if (taskId.isNotEmpty) _taskManager?.cancelTask(taskId);
    }
  }

  int _estimateInputTokens(String message, String systemPrompt) {
    return (systemPrompt.length + message.length) ~/ 4;
  }

  void _trackUsage(
    Map<String, dynamic> responseData,
    String modelId,
    String feature, {
    String taskId = '',
    String? taskType,
    String? sessionId,
  }) {
    final usage = responseData['usage'] as Map<String, dynamic>?;
    if (usage != null) {
      final inputTokens = usage['prompt_tokens'] as int? ?? 0;
      final outputTokens = usage['completion_tokens'] as int? ?? 0;
      // _recordCompletion now invokes onTokenUsage internally, so we no
      // longer call config.onTokenUsage here — that would double-count on the
      // non-streaming OpenRouter/OpenAI paths.
      _recordCompletion(
        taskId: taskId,
        feature: feature,
        modelId: modelId,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        taskType: taskType,
        sessionId: sessionId,
      );
    } else {
      _completeTask(taskId);
    }
  }
}
