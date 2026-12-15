import 'dart:async';

import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/llm_defaults.dart' show defaultModelForProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/llm_response_cache.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;

/// Error from opening the LLM tasks box, or null when the last open
/// succeeded (or has not run yet) (#1767). Watched by surfaces that need
/// to show the task portal is running on in-memory state only, instead
/// of the failure surfacing as an unhandled async error.
final llmTaskManagerInitErrorProvider = StateProvider<String?>((ref) => null);

/// Error from opening the LLM usage records box, or null when the last
/// open succeeded (or has not run yet) (#1767). A failed open means spend
/// is only counted in memory, so Settings must not present the totals as
/// durable history without surfacing this.
final llmUsageMeterInitErrorProvider = StateProvider<String?>((ref) => null);

final llmTaskManagerProvider = Provider<LlmTaskManager>((ref) {
  final manager = LlmTaskManager();
  // init() is fire-and-forget for callers, but its completion is awaitable
  // via manager.initComplete and failures land in initError — never an
  // unhandled async error (#1767). The disposed guard keeps the callback
  // from touching ref after the scope is torn down.
  var disposed = false;
  ref.onDispose(() => disposed = true);
  manager.init();
  unawaited(manager.initComplete.then((_) {
    final error = manager.initError;
    if (!disposed && error != null) {
      ref.read(llmTaskManagerInitErrorProvider.notifier).state = error;
    }
  }));
  return manager;
});

final llmUsageMeterProvider = Provider<LlmUsageMeter>((ref) {
  final meter = LlmUsageMeter();
  var disposed = false;
  ref.onDispose(() => disposed = true);
  meter.init();
  unawaited(meter.initComplete.then((_) {
    final error = meter.initError;
    if (!disposed && error != null) {
      ref.read(llmUsageMeterInitErrorProvider.notifier).state = error;
    }
  }));
  return meter;
});

/// Exposes device/system load so the [IdleExecutor] can defer heavy
/// off-period prep under CPU/battery pressure (Vision Next-Term §4.3).
/// Web has no native sensors → healthy noop; desktop/mobile uses the best-effort
/// platform implementation.
final systemMonitorServiceProvider = Provider<SystemMonitorService>((ref) {
  if (kIsWeb) return const NoopSystemMonitorService();
  return PlatformSystemMonitorService();
});

final llmResponseCacheProvider = Provider<LlmResponseCache>((ref) {
  final cache = LlmResponseCache();
  cache.init();
  return cache;
});

final backupLlmProviderProvider = StateProvider<LlmProvider>((ref) => LlmProvider.openRouter);

final backupApiKeyProvider = StateProvider<ApiCredential>((ref) => const ApiCredential(''));

final backupBaseUrlProvider = StateProvider<String>((ref) => '');

final backupModelProvider = StateProvider<String>((ref) => '');

/// Per-task model configuration. UI in Settings can override individual
/// task model IDs; empty values fall back to the router's sensible defaults.
final taskModelConfigProvider = StateProvider<TaskModelConfig>(
  (ref) => const TaskModelConfig(),
);

/// Routes each [LlmTaskType] to a concrete model ID, applying capability-based
/// fallback when a configured model lacks the required capability.
final modelRouterProvider = Provider<ModelRouter>((ref) {
  final config = ref.watch(taskModelConfigProvider);
  final provider = ref.watch(llmProviderProvider);
  final selected = ref.watch(selectedModelProvider);
  final fallback = selected.isNotEmpty ? selected : defaultModelForProvider(provider);
  return ModelRouter(
    config: config,
    fallbackModelId: fallback,
    provider: provider,
  );
});

/// Creates the [http.Client] owned by each [LlmService] instance.
/// Overridable in tests with counting fakes so a config-change rebuild can
/// be verified to close the previous client (#769).
final llmHttpClientFactoryProvider = Provider<http.Client Function()>(
  (ref) => () => http.Client(),
);

final llmServiceProvider = Provider<LlmService>((ref) {
  final apiKey = ref.watch(apiKeyProvider);
  final apiBaseUrl = ref.watch(apiBaseUrlProvider);
  final llmProvider = ref.watch(llmProviderProvider);
  final taskManager = ref.watch(llmTaskManagerProvider);
  final usageMeter = ref.watch(llmUsageMeterProvider);
  final cache = ref.watch(llmResponseCacheProvider);
  final backupProvider = ref.watch(backupLlmProviderProvider);
  final backupApiKey = ref.watch(backupApiKeyProvider);
  final backupBaseUrl = ref.watch(backupBaseUrlProvider);
  final backupModel = ref.watch(backupModelProvider);
  final requestTimeoutSeconds = ref.watch(
    settingsProvider.select((settings) => settings.requestTimeoutSeconds),
  );
  final httpClientFactory = ref.watch(llmHttpClientFactoryProvider);
  final service = LlmService(
    httpClient: httpClientFactory(),
    config: LlmConfiguration(
      provider: llmProvider,
      credential: apiKey,
      baseUrl: apiBaseUrl,
      requestTimeout: Duration(seconds: requestTimeoutSeconds.clamp(30, 300).toInt()),
      backupProvider: backupProvider,
      backupCredential: backupApiKey,
      backupBaseUrl: backupBaseUrl.isEmpty ? null : backupBaseUrl,
      backupModel: backupModel.isEmpty ? null : backupModel,
    ),
    taskManager: taskManager,
    usageMeter: usageMeter,
    cache: cache,
  );
  // Close the previous client (and its connection pool) whenever the
  // config changes rebuild this provider, instead of leaking it (#769).
  ref.onDispose(service.dispose);
  // Populate the per-user token bucket from the app's student id so the
  // rate limiter actually engages (#386). Rebuilds once the id loads.
  final studentId = ref.watch(studentIdValueProvider);
  if (studentId.isNotEmpty) {
    service.setStudentId(studentId);
  }
  return service;
});

