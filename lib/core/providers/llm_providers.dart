import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/box_owner_registry.dart';
import 'package:studyking/core/services/live_voice.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/llm_defaults.dart'
    show defaultModelForProvider;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/init_gate.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart' show AiModel;
import 'package:studyking/core/services/llm/llm_response_cache.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'dart:async' show unawaited;

import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;

// #2282: these services are handed out through synchronous providers
// (many consumers watch them), so init cannot be awaited here. Instead
// each service makes pre-init use safe: persistence chains await the
// in-flight init, the box load merges rather than clobbering tasks /
// records created in the init window, and an init failure is caught
// and logged by the service (never an unhandled async error, never a
// silent save skip). Await `ready` where an async boundary exists.
//
// #1156: the async boundary is `llmCoreServicesReadyProvider` below -
// startup awaits it before the shell flips ready, so a failed box-backed
// init stops the app instead of running with services that cannot persist.

final llmTaskManagerProvider = Provider<LlmTaskManager>((ref) {
  final manager = LlmTaskManager();
  unawaited(manager.init());
  BoxOwnerRegistry.register(
    HiveBoxNames.llmTasks,
    manager,
    manager.reloadFromBox,
  );
  ref.onDispose(
    () => BoxOwnerRegistry.unregister(HiveBoxNames.llmTasks, manager),
  );
  return manager;
});

final llmUsageMeterProvider = Provider<LlmUsageMeter>((ref) {
  final meter = LlmUsageMeter();
  unawaited(meter.init());
  BoxOwnerRegistry.register(
    HiveBoxNames.llmUsageRecords,
    meter,
    meter.reloadFromBox,
  );
  ref.onDispose(() {
    BoxOwnerRegistry.unregister(HiveBoxNames.llmUsageRecords, meter);
    meter.dispose();
  });
  return meter;
});

/// Total-token revision of [llmUsageMeterProvider].
///
/// [LlmUsageMeter] is a [ChangeNotifier], but a plain
/// `ref.watch(llmUsageMeterProvider)` only yields the (stable) meter
/// instance, so watchers never rebuild when usage is recorded. This
/// notifier subscribes to the meter and republishes its total token count
/// as provider state: watching this provider in a widget rebuilds it on
/// every recorded/cleared usage entry (#992). Because it watches the meter
/// provider itself, an overridden meter instance drives it too.
class LlmUsageRevisionNotifier extends Notifier<int> {
  @override
  int build() {
    final meter = ref.watch(llmUsageMeterProvider);
    void onUsageChanged() {
      state = meter.getTotalTokens();
    }

    meter.addListener(onUsageChanged);
    ref.onDispose(() => meter.removeListener(onUsageChanged));
    return meter.getTotalTokens();
  }
}

final llmUsageRevisionProvider =
    NotifierProvider<LlmUsageRevisionNotifier, int>(
  LlmUsageRevisionNotifier.new,
);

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
  // See #2282 note above: writes made while init is in flight are
  // deferred by the cache until the box is ready.
  unawaited(cache.init());
  return cache;
});

/// Message naming every box-backed LLM service whose init failed, or null
/// when all of them initialized (#1156).
///
/// [InitGate.ready] completes normally even after a failed init (the gate
/// logs instead of throwing), so readiness alone is not enough: callers must
/// check [InitGate.initFailed] after awaiting. Exposed for tests.
String? llmCoreInitFailureMessage(Iterable<InitGate> services) {
  final failed = <String>[
    for (final service in services)
      if (service.initFailed) service.initLabel,
  ];
  if (failed.isEmpty) return null;
  return 'LLM core services failed to initialize: ${failed.join(', ')}. '
      'Their data cannot be persisted this run; restart the app to retry.';
}

/// Startup boundary for the box-backed LLM core services (#1156).
///
/// The providers above stay synchronous because many consumers watch them,
/// and each service's [InitGate] keeps pre-init use safe (#2282). This is
/// the single place that awaits those inits and surfaces a failure: startup
/// awaits it before flipping the shell ready, and retry invalidates it.
/// Init is idempotent, so this shares the future the synchronous providers
/// already started instead of opening a box twice.
final llmCoreServicesReadyProvider = FutureProvider<void>((ref) async {
  final taskManager = ref.watch(llmTaskManagerProvider);
  final usageMeter = ref.watch(llmUsageMeterProvider);
  final responseCache = ref.watch(llmResponseCacheProvider);
  await Future.wait<void>([
    taskManager.init(),
    usageMeter.init(),
    responseCache.init(),
  ]);
  final failure = llmCoreInitFailureMessage([
    taskManager,
    usageMeter,
    responseCache,
  ]);
  if (failure != null) throw ResultReadError(failure);
});

final backupLlmProviderProvider = StateProvider<LlmProvider>((ref) => LlmProvider.openRouter);

final jevApiKeyProvider = StateProvider<ApiCredential>((ref) => const ApiCredential(''));

final backupApiKeyProvider = StateProvider<ApiCredential>((ref) => const ApiCredential(''));

final backupBaseUrlProvider = StateProvider<String>((ref) => '');

final backupModelProvider = StateProvider<String>((ref) => '');

/// Per-task model configuration. UI in Settings can override individual
/// task model IDs; empty values fall back to the router's sensible defaults.
final taskModelConfigProvider = StateProvider<TaskModelConfig>(
  (ref) => const TaskModelConfig(),
);

/// Cached model catalog entries from the most recent provider query, used by
/// [modelRouterProvider] to read provider-reported capabilities (e.g. vision).
final availableModelsProvider = StateProvider<List<AiModel>>(
  (ref) => const [],
);

/// Routes each [LlmTaskType] to a concrete model ID, applying capability-based
/// fallback when a configured model lacks the required capability.
final modelRouterProvider = Provider<ModelRouter>((ref) {
  final provider = ref.watch(llmProviderProvider);
  final config = ref.watch(taskModelConfigProvider).forProvider(provider);
  final selected = ref.watch(selectedModelProvider);
  final models = ref.watch(availableModelsProvider);
  final fallback = selected.isNotEmpty ? selected : defaultModelForProvider(provider);
  return ModelRouter(
    config: config,
    fallbackModelId: fallback,
    provider: provider,
    modelMetadata: {for (final model in models) model.id: model},
  );
});

/// Creates the [http.Client] owned by each [LlmService] instance.
/// Overridable in tests with counting fakes so a config-change rebuild can
/// be verified to close the previous client (#769).
final llmHttpClientFactoryProvider = Provider<http.Client Function()>(
  (ref) => () => http.Client(),
);

final jevDocumentServiceProvider = Provider<JevDocumentService?>((ref) {
  final key = ref.watch(jevApiKeyProvider);
  if (key.isEmpty) return null;
  final client = ref.watch(llmHttpClientFactoryProvider)();
  ref.onDispose(client.close);
  return JevDocumentService(
    key: key,
    client: client,
    meter: ref.watch(llmUsageMeterProvider),
  );
});

/// Embeddings client shared by the semantic retrieval stack.
///
/// Null when the active provider needs an API key and none is configured:
/// retrieval then stays on the lexical path (the documented fallback in
/// `SourceChunkIndex.search`) instead of spending embedding tokens against
/// an unusable endpoint. Keyless local providers (Ollama) still get a
/// service. The service owns its HTTP client and is disposed with the
/// provider (see [EmbeddingService.dispose]).
final embeddingServiceProvider = Provider<EmbeddingService?>((ref) {
  final apiKey = ref.watch(apiKeyProvider);
  final provider = ref.watch(llmProviderProvider);
  if (apiKey.isEmpty && !LlmConfiguration.isKeylessProvider(provider)) {
    return null;
  }
  final service = EmbeddingService(
    apiKey: apiKey.reveal(),
    baseUrl: ref.watch(apiBaseUrlProvider),
    provider: provider,
    usageMeter: ref.watch(llmUsageMeterProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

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
    // Resolve the live UI locale when a user-facing message is produced
    // (#2440); LLM-facing prompt text stays invariant English.
    localeName: () => ref.read(localeProvider).languageCode,
  );
  // Close the previous client (and its connection pool) whenever the
  // config changes rebuild this provider, instead of leaking it (#769).
  ref.onDispose(service.dispose);
  // Populate the per-user token bucket from the app's student id so the
  // rate limiter actually engages (#386). Read (do not watch) the id: a late
  // load must not rebuild this provider and dispose an in-flight service
  // (#2117). The listener forwards later values to the same instance.
  final studentId = ref.read(studentIdValueProvider);
  if (studentId.isNotEmpty) {
    service.setStudentId(studentId);
  }
  ref.listen(studentIdValueProvider, (_, next) {
    if (next.isNotEmpty) service.setStudentId(next);
  });
  return service;
});

/// Resolve only a direct native BYOK account. Never forward a proxy key.
final liveVoiceFactoryProvider = Provider<LiveVoice Function()?>((ref) {
  final base = ref.watch(apiBaseUrlProvider).trim().replaceFirst(RegExp(r'/+$'), '');
  final key = ref.watch(apiKeyProvider);
  final url = base.isEmpty ? ApiConfig.openAIDefaultUrl : base;
  if (kIsWeb || ref.watch(llmProviderProvider) != LlmProvider.openAI ||
      key.isEmpty || url != 'https://api.openai.com/v1') {
    return null;
  }
  final meter = ref.watch(llmUsageMeterProvider);
  final tasks = ref.watch(llmTaskManagerProvider);
  return () => OpenAiLiveVoice(key, usageMeter: meter, taskManager: tasks);
});


/// ASR engine for audio/video transcription.
///
/// The Whisper endpoint is OpenAI-compatible, so it reuses the credential
/// and base URL configured for the active LLM provider (Settings → API
/// configuration) instead of the never-populated build-time `ApiSecrets`
/// (#829). Only providers that can expose such an endpoint enable it;
/// otherwise the no-op engine keeps transcription on the text-LLM fallback.
final whisperAsrEngineProvider = Provider<AsrEngine>((ref) {
  final provider = ref.watch(llmProviderProvider);
  final apiKey = ref.watch(apiKeyProvider);
  final baseUrl = ref.watch(apiBaseUrlProvider);
  final hasOpenAiCompatibleEndpoint =
      provider == LlmProvider.openAI ||
      (provider == LlmProvider.custom && baseUrl.isNotEmpty);
  if (!hasOpenAiCompatibleEndpoint || apiKey.isEmpty) {
    return NoopAsrEngine();
  }
  final engine = WhisperApiAsrEngine(
    apiKey: apiKey.reveal(),
    baseUrl: baseUrl,
    model: ApiConfig.whisperModel,
    allowLocalHttp: provider == LlmProvider.custom,
    usageMeter: ref.watch(llmUsageMeterProvider),
  );
  // The engine is shared by the pipeline, the standalone extractor and the
  // document extractor; this provider is its single owner.
  ref.onDispose(engine.dispose);
  return engine;
});

final llmAnswerEvaluatorProvider = Provider<LlmAnswerEvaluator>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  // Rich answers include drawings/graphs, so the grading client must reach a
  // model that can actually see the submission.
  final router = ref.watch(modelRouterProvider);
  final evaluationModelId = router.resolve(LlmTaskType.evaluation);
  final modelId = router.resolveMultimodal(
    preferredModelId: evaluationModelId,
  );
  final asrEngine = ref.watch(whisperAsrEngineProvider);
  // The student reads these verdicts. Localize them once the app locale is
  // resolved; before the first frame `l10nProvider` is null and the English
  // defaults keep the previous behavior (#3573).
  final l10n = ref.watch(l10nProvider);
  return LlmAnswerEvaluator(
    llmClient: LlmGradingMultimodalClient(
      llmService: llmService,
      modelId: modelId,
    ),
    // ASR transcripts are graded by text: a paraphrase mismatch must reach
    // the LLM (or manual review), never an automatic incorrect verdict (#2141).
    textLlmClient: LlmGradingTextClient(
      llmService: llmService,
      modelId: evaluationModelId,
    ),
    transcriptionService: WhisperTranscriptionService(
      asrEngine: asrEngine,
      language: ref.watch(localeProvider).languageCode,
    ),
    messages: l10n == null
        ? ValidationMessagesForEvaluator.english
        : ValidationMessagesForEvaluator.fromLocalizations(l10n),
  );
});
