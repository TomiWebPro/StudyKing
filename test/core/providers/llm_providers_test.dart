import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdProvider, studentIdValueProvider;
import 'package:studyking/core/services/init_gate.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Hand-written fake for the InitGate contract (#1156): a box-backed service
/// whose init can fail without opening a real Hive box.
class _FakeGate with InitGate {
  _FakeGate(this.initLabel);

  @override
  final String initLabel;

  @override
  final Logger initLogger = const Logger('_FakeGate');
}

/// Hand-written fake: counts [close] calls so provider-lifecycle tests can
/// prove the previous service's client is closed on rebuild (#769).
class _CountingHttpClient extends http.BaseClient {
  int closeCount = 0;
  bool get closed => closeCount > 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(const Stream.empty(), 200);
  }

  @override
  void close() {
    closeCount++;
    super.close();
  }
}

/// [HttpClient] that only records [close], so a test can observe that a
/// provider's `ref.onDispose` released the client it created. Every other
/// member is unused and forwarded to [noSuchMethod].
class _RecordingIoHttpClient implements HttpClient {
  bool closed = false;

  @override
  void close({bool force = false}) {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Live only uses direct OpenAI credentials', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(apiKeyProvider.notifier).state = const ApiCredential('fake');
    expect(container.read(liveVoiceFactoryProvider), isNull);
    container.read(llmProviderProvider.notifier).state = LlmProvider.openAI;
    container.read(apiBaseUrlProvider.notifier).state = 'https://proxy.invalid/v1';
    expect(container.read(liveVoiceFactoryProvider), isNull);
    container.read(apiBaseUrlProvider.notifier).state = 'https://api.openai.com/v1/';
    expect(container.read(liveVoiceFactoryProvider), kIsWeb ? isNull : isNotNull);
    container.read(apiKeyProvider.notifier).state = const ApiCredential('');
    expect(container.read(liveVoiceFactoryProvider), isNull);
  });

  // Pre-open the LLM boxes plainly (as the service tests do) so the
  // provider-started init() calls find them open and bypass the
  // encrypted-open path, which needs platform secure storage (#2282).
  late String hivePath;

  setUpAll(() async {
    hivePath = Directory.systemTemp.createTempSync('llm_providers_test_').path;
    Hive.init(hivePath);
    await Hive.openBox<dynamic>(HiveBoxNames.llmTasks);
    await Hive.openBox<dynamic>(HiveBoxNames.llmUsageRecords);
    await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
  });

  tearDownAll(() async {
    try {
      await Hive.close();
    } on PathNotFoundException catch (error, stackTrace) {
      // Hive 2.2's VM backend deletes each box's lock file during close
      // without tolerating one that is already gone. A failed open's
      // unawaited cleanup close (the same race documented in
      // HiveInitializer._open) can delete it first, failing this teardown
      // even though every box actually closed. The temp dir is removed
      // below, so nothing leaks.
      debugPrint(
        'Ignoring Hive lock-file race during teardown: $error\n$stackTrace',
      );
    } finally {
      final dir = Directory(hivePath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });

  group('llm providers - default values', () {
    test('llmTaskManagerProvider creates provider', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final taskManager = container.read(llmTaskManagerProvider);
      expect(taskManager, isNotNull);
      // A Provider caches: repeated reads hand out the one task manager,
      // so tasks registered anywhere stay visible to the portal.
      expect(container.read(llmTaskManagerProvider), same(taskManager));
    });

    test('llmUsageMeterProvider creates provider', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final meter = container.read(llmUsageMeterProvider);
      expect(meter, isNotNull);
      // One meter per container: usage recorded through any consumer is
      // summed in the same instance.
      expect(container.read(llmUsageMeterProvider), same(meter));
    });

    test('llmUsageRevisionProvider tracks usage recorded through the meter (#992)',
        () {
      final meter = LlmUsageMeter();
      addTearDown(meter.dispose);
      final container = ProviderContainer(
        overrides: [
          llmUsageMeterProvider.overrideWithValue(meter),
        ],
      );
      addTearDown(container.dispose);

      final seen = <int>[];
      final subscription = container.listen<int>(
        llmUsageRevisionProvider,
        (_, next) => seen.add(next),
      );
      addTearDown(subscription.close);

      expect(container.read(llmUsageRevisionProvider), 0);

      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
      );
      // Behavioural assertion: recording through the overridden meter
      // republishes the new total through the revision provider, which is
      // what rebuilds the Settings token summary.
      expect(container.read(llmUsageRevisionProvider), 150);
      expect(seen, contains(150));

      meter.recordUsage(
        id: 'r2',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 20,
        outputTokens: 30,
      );
      expect(container.read(llmUsageRevisionProvider), 200);

      meter.clear();
      expect(container.read(llmUsageRevisionProvider), 0);
    });

    test('apiKeyProvider defaults to empty and stores updates', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(apiKeyProvider).reveal(), isEmpty);
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('sk-test-key');
      expect(container.read(apiKeyProvider).reveal(), 'sk-test-key');
    });

    test('availableModelsProvider starts empty until a catalog is fetched', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(availableModelsProvider), isEmpty);
    });
  });

  group('llmServiceProvider wiring', () {
    test('uses default config from dependency providers', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final service = container.read(llmServiceProvider);
      expect(service.config.apiKey, isEmpty);
      expect(service.config.provider, equals(LlmProvider.openRouter));
      expect(service.config.baseUrl, equals(ApiConfig.openRouterBaseUrlString));
    });

    test('reflects overridden apiKey', () {
      final container = ProviderContainer(
        overrides: [
          apiKeyProvider.overrideWith((ref) => ApiCredential('test-api-key')),
        ],
      );
      addTearDown(() => container.dispose());
      final service = container.read(llmServiceProvider);
      expect(service.config.apiKey, equals('test-api-key'));
    });

    test('reflects overridden apiBaseUrl', () {
      final container = ProviderContainer(
        overrides: [
          apiBaseUrlProvider.overrideWith((ref) => 'https://custom.url'),
        ],
      );
      addTearDown(() => container.dispose());
      final service = container.read(llmServiceProvider);
      expect(service.config.baseUrl, equals('https://custom.url'));
    });

    test('reflects overridden llmProvider', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.ollama),
        ],
      );
      addTearDown(() => container.dispose());
      final service = container.read(llmServiceProvider);
      expect(service.config.provider, equals(LlmProvider.ollama));
    });

    test('reads apiKeyProvider overrides', () {
      final container = ProviderContainer(
        overrides: [
          apiKeyProvider.overrideWith((ref) => ApiCredential('overridden-key')),
        ],
      );
      addTearDown(() => container.dispose());
      expect(container.read(apiKeyProvider).reveal(), equals('overridden-key'));
    });

    test('llmServiceProvider reflects provider change to ollama', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(llmProviderProvider.notifier).state = LlmProvider.ollama;
      container.read(apiBaseUrlProvider.notifier).state = 'http://localhost:11434';

      final llm = container.read(llmServiceProvider);
      expect(llm.config.provider, equals(LlmProvider.ollama));
      expect(llm.config.baseUrl, equals('http://localhost:11434'));
    });

    test('llmServiceProvider reflects provider change to openAI', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(llmProviderProvider.notifier).state = LlmProvider.openAI;
      container.read(apiBaseUrlProvider.notifier).state = 'https://api.openai.com/v1';
      container.read(apiKeyProvider.notifier).state = ApiCredential('sk-test-key');

      final llm = container.read(llmServiceProvider);
      expect(llm.config.provider, equals(LlmProvider.openAI));
      expect(llm.config.baseUrl, equals('https://api.openai.com/v1'));
      expect(llm.config.apiKey, equals('sk-test-key'));
    });

    test('llmServiceProvider updates when apiBaseUrlProvider changes', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(apiBaseUrlProvider.notifier).state = 'https://custom.url/v1';
      container.read(apiKeyProvider.notifier).state = ApiCredential('custom-key');

      final llm = container.read(llmServiceProvider);
      expect(llm.config.provider, equals(LlmProvider.openRouter));
      expect(llm.config.baseUrl, equals('https://custom.url/v1'));
      expect(llm.config.apiKey, equals('custom-key'));
    });

    test('llmServiceProvider with provider override constructs correct LlmConfiguration', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.ollama),
          apiBaseUrlProvider.overrideWith((ref) => 'http://localhost:11434'),
          apiKeyProvider.overrideWith((ref) => ApiCredential('ollama-key')),
        ],
      );
      addTearDown(container.dispose);

      final llm = container.read(llmServiceProvider);
      expect(llm.config.provider, equals(LlmProvider.ollama));
      expect(llm.config.baseUrl, equals('http://localhost:11434'));
      expect(llm.config.apiKey, equals('ollama-key'));
    });

    test('closes previous http client when config changes (#769)', () {
      final created = <_CountingHttpClient>[];
      final container = ProviderContainer(
        overrides: [
          llmHttpClientFactoryProvider.overrideWith(
            (ref) => () {
              final client = _CountingHttpClient();
              created.add(client);
              return client;
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      final subscription = container.listen<LlmService>(
        llmServiceProvider,
        (_, __) {},
      );
      addTearDown(subscription.close);

      final first = container.read(llmServiceProvider);
      expect(created, hasLength(1));
      expect(created.single.closed, isFalse);

      // Changing a watched config provider rebuilds llmServiceProvider;
      // the previous service must be disposed, closing its client.
      container.read(apiKeyProvider.notifier).state =
          ApiCredential('rotated-key');

      final second = container.read(llmServiceProvider);
      expect(identical(first, second), isFalse);
      expect(second.config.apiKey, equals('rotated-key'));
      expect(created, hasLength(2));
      expect(created[0].closed, isTrue,
          reason: 'previous client must be closed on rebuild');
      expect(created[0].closeCount, 1);
      expect(created[1].closed, isFalse,
          reason: 'current client must stay open');
    });

    test('populates the rate-limit bucket from studentIdValueProvider', () {
      expect(
        LlmService.debugBucketFor('provider-wiring-student'),
        isNull,
      );
      final container = ProviderContainer(
        overrides: [
          studentIdValueProvider.overrideWith(
            (ref) => 'provider-wiring-student',
          ),
        ],
      );
      addTearDown(() => container.dispose());

      container.read(llmServiceProvider);

      // Behavioural assertion: the provider passes the app's student id into
      // the service, so the per-user token bucket engages (#386).
      expect(
        LlmService.debugBucketFor('provider-wiring-student'),
        isNotNull,
      );
    });

    test('late student id load does not rebuild or dispose the service (#2117)',
        () async {
      final created = <_CountingHttpClient>[];
      final studentId = Completer<String>();
      final container = ProviderContainer(
        overrides: [
          llmHttpClientFactoryProvider.overrideWith(
            (ref) => () {
              final client = _CountingHttpClient();
              created.add(client);
              return client;
            },
          ),
          studentIdProvider.overrideWith((ref) => studentId.future),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen<LlmService>(
        llmServiceProvider,
        (_, __) {},
      );
      addTearDown(subscription.close);

      final first = container.read(llmServiceProvider);
      expect(created, hasLength(1));

      studentId.complete('late-student-id');
      await container.read(studentIdProvider.future);
      // Let the resolved value propagate to llmServiceProvider's listener.
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // The service is not rebuilt, so an in-flight request keeps its
      // client: the previous behaviour disposed it when the id resolved.
      expect(container.read(llmServiceProvider), same(first));
      expect(created.single.closed, isFalse);
      // The late id still reaches the per-user rate limiter.
      expect(LlmService.debugBucketFor('late-student-id'), isNotNull);
    });
  });

  group('defaultModelForProvider', () {
    test('returns correct defaults per provider', () {
      expect(defaultModelForProvider(LlmProvider.openRouter),
          equals(openRouterDefaultModel));
      expect(defaultModelForProvider(LlmProvider.ollama), equals('llama3'));
      expect(defaultModelForProvider(LlmProvider.openAI), equals('gpt-4o-mini'));
    });
  });

  group('error-state handling', () {
    test('llmServiceProvider handles empty API key gracefully', () {
      final container = ProviderContainer(
        overrides: [
          apiKeyProvider.overrideWith((ref) => ApiCredential('')),
        ],
      );
      addTearDown(() => container.dispose());

      final service = container.read(llmServiceProvider);
      expect(service.config.apiKey, isEmpty);
      expect(service.config.apiKey, '');
    });

    test('llmTaskManagerProvider handles repeated initialization', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final taskManager = container.read(llmTaskManagerProvider);
      expect(taskManager, isNotNull);
      expect(container.read(llmTaskManagerProvider), same(taskManager));
    });
  });

  group('provider isolation', () {
    test('different containers have different provider instances', () {
      final container1 = ProviderContainer();
      final container2 = ProviderContainer();
      addTearDown(() => container1.dispose());
      addTearDown(() => container2.dispose());

      final service1 = container1.read(llmServiceProvider);
      final service2 = container2.read(llmServiceProvider);
      expect(identical(service1, service2), isFalse);
    });

    test('overrides in one container do not affect another', () {
      final container1 = ProviderContainer(
        overrides: [
          apiKeyProvider.overrideWith((ref) => ApiCredential('container1-key')),
        ],
      );
      final container2 = ProviderContainer();
      addTearDown(() => container1.dispose());
      addTearDown(() => container2.dispose());

      expect(container1.read(apiKeyProvider).reveal(), equals('container1-key'));
      expect(container2.read(apiKeyProvider).reveal(), isEmpty);
    });
  });

  group('modelRouterProvider', () {
    test('falls back to selected model for tutor/mentor when no per-task config', () {
      final container = ProviderContainer(
        overrides: [
          selectedModelProvider.overrideWith((ref) => 'my-main-model'),
        ],
      );
      addTearDown(() => container.dispose());
      final router = container.read(modelRouterProvider);
      expect(router.resolve(LlmTaskType.tutor), equals('my-main-model'));
      expect(router.resolve(LlmTaskType.mentor), equals('my-main-model'));
    });

    test('honors explicit per-task configuration over the selected model', () {
      final container = ProviderContainer(
        overrides: [
          selectedModelProvider.overrideWith((ref) => 'my-main-model'),
          taskModelConfigProvider.overrideWith(
            (ref) => const TaskModelConfig(mentorModelId: 'mentor-special'),
          ),
        ],
      );
      addTearDown(() => container.dispose());
      final router = container.read(modelRouterProvider);
      expect(router.resolve(LlmTaskType.mentor), equals('mentor-special'));
      // Tutor still uses the selected model.
      expect(router.resolve(LlmTaskType.tutor), equals('my-main-model'));
    });

    test('falls back to default model when no selected model is set', () {
      final container = ProviderContainer(
        overrides: [
          selectedModelProvider.overrideWith((ref) => ''),
          llmProviderProvider.overrideWith((ref) => LlmProvider.openAI),
        ],
      );
      addTearDown(() => container.dispose());
      final router = container.read(modelRouterProvider);
      expect(router.resolve(LlmTaskType.tutor), equals('gpt-4o-mini'));
    });

    test('routes classification to a cheap default regardless of main model', () {
      final container = ProviderContainer(
        overrides: [
          selectedModelProvider.overrideWith((ref) => 'my-main-model'),
          llmProviderProvider.overrideWith((ref) => LlmProvider.openRouter),
        ],
      );
      addTearDown(() => container.dispose());
      final router = container.read(modelRouterProvider);
      expect(router.resolve(LlmTaskType.classification), equals('google/gemma-3-4b-it'));
    });

    test('passes availableModelsProvider metadata to ModelRouter', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.openCodeGo),
          selectedModelProvider.overrideWith((ref) => 'glm-5.3'),
          availableModelsProvider.overrideWith(
            (ref) => const [
              AiModel(
                id: 'glm-5.3',
                name: 'GLM-5.3',
                provider: 'OpenCode Go',
                supportsVision: false,
              ),
              AiModel(
                id: 'hy4-flash',
                name: 'Hy4 flash',
                provider: 'OpenCode Go',
                supportsVision: true,
              ),
            ],
          ),
        ],
      );
      addTearDown(() => container.dispose());
      final router = container.read(modelRouterProvider);
      expect(router.resolveMultimodal(), equals('hy4-flash'));
    });
  });

  // ------------------------------------------------------------------
  // Vision Next-Term §4.3 / §4.4: SystemMonitorService provider wiring.
  // On web it returns the healthy NoopSystemMonitorService; on other
  // platforms it returns PlatformSystemMonitorService.
  // ------------------------------------------------------------------
  group('systemMonitorServiceProvider', () {
    test('returns a SystemMonitorService instance', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final monitor = container.read(systemMonitorServiceProvider);
      expect(monitor, isA<SystemMonitorService>());
      expect(container.read(systemMonitorServiceProvider), same(monitor));
    });

    test('canRunHeavyPrepNow returns a boolean without throwing', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final monitor = container.read(systemMonitorServiceProvider);
      // Must not throw regardless of platform sensor availability.
      expect(() => monitor.canRunHeavyPrepNow, returnsNormally);
      expect(monitor.canRunHeavyPrepNow, isA<bool>());
    });

    test('on non-web returns PlatformSystemMonitorService', () {
      if (kIsWeb) return; // Skip on web — provider returns Noop there.

      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final monitor = container.read(systemMonitorServiceProvider);
      expect(monitor, isA<PlatformSystemMonitorService>());
      expect(monitor, same(container.read(systemMonitorServiceProvider)));
    });

    test('on web returns NoopSystemMonitorService', () {
      if (!kIsWeb) return; // Skip on non-web — provider returns Platform there.

      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final monitor = container.read(systemMonitorServiceProvider);
      expect(monitor, isA<NoopSystemMonitorService>());
      expect(monitor.canRunHeavyPrepNow, isTrue);
    });

    test('supports dependency injection via overrideWithValue', () {
      final fake = NoopSystemMonitorService();
      final container = ProviderContainer(
        overrides: [
          systemMonitorServiceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(() => container.dispose());

      // Behavioural assertion: the override is honoured, proving the provider
      // supports Riverpod DI so the IdleExecutor tests can inject fakes.
      expect(container.read(systemMonitorServiceProvider), same(fake));
      expect(container.read(systemMonitorServiceProvider).canRunHeavyPrepNow,
          isTrue);
    });
  });

  // ------------------------------------------------------------------
  // #2282: the providers hand out services whose init() is still in
  // flight. A consumer that persists immediately — before init could
  // possibly have completed (no await between read and mutation) —
  // must not lose the write: persistence waits for init.
  // ------------------------------------------------------------------
  group('provider init window (#2282)', () {
    test('llmTaskManagerProvider persists a task created immediately',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.llmTasks);
      await box.clear();

      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final manager = container.read(llmTaskManagerProvider);
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      await manager.persistenceComplete;

      final reloaded = LlmTaskManager();
      await reloaded.init();
      expect(reloaded.tasks.map((t) => t.id), contains(taskId));
    });

    test('llmUsageMeterProvider persists a record created immediately',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.llmUsageRecords);
      await box.clear();

      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final meter = container.read(llmUsageMeterProvider);
      meter.recordUsage(
        id: 'provider-window-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      await meter.persistenceComplete;

      final reloaded = LlmUsageMeter();
      await reloaded.init();
      expect(reloaded.getRecords().map((r) => r.id),
          contains('provider-window-1'));
    });
  });

  group('llmAnswerEvaluatorProvider messages (#3573)', () {
    // The evaluator reads the student id. Without one the id store of the
    // machine decides, and a read that fails in time throws.
    final identified = [
      studentIdValueProvider.overrideWithValue('student-1'),
    ];

    test('falls back to English before the app locale is resolved', () async {
      final container = ProviderContainer(overrides: identified);
      addTearDown(() => container.dispose());

      expect(container.read(l10nProvider), isNull);
      final evaluator = container.read(llmAnswerEvaluatorProvider);
      final result = await evaluator.evaluateGraphDrawing('', null);

      expect(
        result.data!.feedback,
        ValidationMessagesForEvaluator.english.noDrawingDetected,
      );
    });

    test('uses the Spanish ARB verdicts once l10nProvider holds es', () async {
      final es = lookupAppLocalizations(const Locale('es'));
      final container = ProviderContainer(overrides: identified);
      addTearDown(() => container.dispose());
      container.read(l10nProvider.notifier).state = es;

      final evaluator = container.read(llmAnswerEvaluatorProvider);
      final drawing = await evaluator.evaluateGraphDrawing('', null);
      final upload = await evaluator.evaluateFileUpload('', null);

      expect(drawing.data!.feedback, es.noDrawingDetected);
      expect(upload.data!.feedback, es.addAnswerBeforeSubmitting);
      expect(
        drawing.data!.feedback,
        isNot(ValidationMessagesForEvaluator.english.noDrawingDetected),
      );
    });

    test('rebuilds the evaluator when the locale changes', () async {
      final container = ProviderContainer(overrides: identified);
      addTearDown(() => container.dispose());

      final before = container.read(llmAnswerEvaluatorProvider);
      container.read(l10nProvider.notifier).state =
          lookupAppLocalizations(const Locale('es'));
      final after = container.read(llmAnswerEvaluatorProvider);

      expect(identical(before, after), isFalse);
      final result = await after.evaluateGraphDrawing('', null);
      expect(
        result.data!.feedback,
        lookupAppLocalizations(const Locale('es')).noDrawingDetected,
      );
      final beforeResult = await before.evaluateGraphDrawing('', null);
      expect(
        beforeResult.data!.feedback,
        ValidationMessagesForEvaluator.english.noDrawingDetected,
      );
    });
  });
  // ------------------------------------------------------------------
  // #1156: the startup boundary awaits the box-backed LLM services'
  // init and surfaces a failure instead of dropping the future.
  // ------------------------------------------------------------------
  group('llmCoreServicesReadyProvider (#1156)', () {
    test('completes after the box-backed services initialize', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final manager = container.read(llmTaskManagerProvider);
      await container.read(llmCoreServicesReadyProvider.future);

      // Behavioural assertion: awaiting the boundary also settled the
      // service's own init - they share the idempotent InitGate future.
      expect(manager.initStarted, isTrue);
      expect(manager.initFailed, isFalse);
    });

    test('llmCoreInitFailureMessage is null when every service is healthy',
        () async {
      final gate = _FakeGate('LlmUsageMeter');
      await gate.initOnce(() async {});

      expect(llmCoreInitFailureMessage([gate]), isNull);
    });

    test('llmCoreInitFailureMessage names each failed service', () async {
      final failing = _FakeGate('LlmTaskManager');
      await failing.initOnce(() async => throw StateError('box exploded'));
      final alsoFailing = _FakeGate('LlmResponseCache');
      await alsoFailing.initOnce(() async => throw StateError('no cache'));
      final healthy = _FakeGate('LlmUsageMeter');
      await healthy.initOnce(() async {});

      final message =
          llmCoreInitFailureMessage([healthy, failing, alsoFailing]);

      expect(message, isNotNull);
      expect(message, contains('LlmTaskManager'));
      expect(message, contains('LlmResponseCache'));
      expect(message, isNot(contains('LlmUsageMeter')));
      expect(message, contains('restart'));
    });
  });

  // #829: the Whisper endpoint is OpenAI-compatible, so the ASR engine
  // reuses the credential/base URL configured for the active provider
  // instead of the never-populated build-time secrets.
  // ------------------------------------------------------------------
  group('whisperAsrEngineProvider (#829)', () {
    test('defaults to the no-op engine without a configured key', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final engine = container.read(whisperAsrEngineProvider);
      expect(engine, isA<NoopAsrEngine>());
      // Without a configured key nothing can transcribe.
      expect(engine.isAvailable, isFalse);
    });

    test('openAI provider with a key enables the whisper engine', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.openAI),
          apiKeyProvider.overrideWith(
            (ref) => const ApiCredential('sk-openai'),
          ),
          apiBaseUrlProvider.overrideWith((ref) => 'https://api.openai.com/v1'),
        ],
      );
      addTearDown(container.dispose);

      final engine = container.read(whisperAsrEngineProvider);
      expect(engine, isA<WhisperApiAsrEngine>());
      expect(engine.isAvailable, isTrue);
    });

    test('openAI provider without a key stays no-op', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.openAI),
          apiKeyProvider.overrideWith((ref) => const ApiCredential('')),
        ],
      );
      addTearDown(container.dispose);

      final engine = container.read(whisperAsrEngineProvider);
      expect(engine, isA<NoopAsrEngine>());
      expect(engine.isAvailable, isFalse);
    });

    test('openRouter provider does not enable ASR', () {
      // OpenRouter serves chat completions, not /audio/transcriptions.
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.openRouter),
          apiKeyProvider.overrideWith(
            (ref) => const ApiCredential('sk-or-key'),
          ),
        ],
      );
      addTearDown(container.dispose);

      final engine = container.read(whisperAsrEngineProvider);
      expect(engine, isA<NoopAsrEngine>());
      expect(engine.isAvailable, isFalse);
    });

    test('custom provider needs an explicit base URL', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.custom),
          apiKeyProvider.overrideWith((ref) => const ApiCredential('sk-local')),
          apiBaseUrlProvider.overrideWith((ref) => ''),
        ],
      );
      addTearDown(container.dispose);

      final engine = container.read(whisperAsrEngineProvider);
      expect(engine, isA<NoopAsrEngine>());
      // A custom endpoint without a base URL cannot be called.
      expect(engine.isAvailable, isFalse);
    });

    test('custom provider with a base URL enables the whisper engine', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.custom),
          apiKeyProvider.overrideWith((ref) => const ApiCredential('sk-local')),
          apiBaseUrlProvider.overrideWith((ref) => 'http://localhost:8080/v1'),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(whisperAsrEngineProvider),
        isA<WhisperApiAsrEngine>(),
      );
    });

    test('rebuilds when the key is entered at runtime', () {
      final container = ProviderContainer(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.openAI),
          apiKeyProvider.overrideWith((ref) => const ApiCredential('')),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(whisperAsrEngineProvider), isA<NoopAsrEngine>());
      container.read(apiKeyProvider.notifier).state = const ApiCredential(
        'sk-entered-later',
      );
      expect(
        container.read(whisperAsrEngineProvider),
        isA<WhisperApiAsrEngine>(),
      );
    });

    test(
      'requests go to the configured endpoint with the configured key',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final requests = <({String path, String? authorization})>[];
        server.listen((request) async {
          await request.drain<void>();
          requests.add((
            path: request.uri.path,
            authorization: request.headers.value(
              HttpHeaders.authorizationHeader,
            ),
          ));
          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write('{"text":"hello from whisper"}');
          await request.response.close();
        });

        final container = ProviderContainer(
          overrides: [
            llmProviderProvider.overrideWith((ref) => LlmProvider.custom),
            apiKeyProvider.overrideWith(
              (ref) => const ApiCredential('sk-local'),
            ),
            apiBaseUrlProvider.overrideWith(
              (ref) => 'http://127.0.0.1:${server.port}/v1',
            ),
          ],
        );
        addTearDown(container.dispose);

        final dir = Directory.systemTemp.createTempSync('whisper_route_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/clip.mp3')..writeAsBytesSync([1, 2, 3]);

        final result = await container
            .read(whisperAsrEngineProvider)
            .transcribeFile(filePath: file.path);

        expect(result.text, 'hello from whisper');
        expect(result.extractionMethod, 'whisper_api');
        expect(requests, hasLength(1));
        expect(requests.single.path, '/v1/audio/transcriptions');
        expect(requests.single.authorization, 'Bearer sk-local');
      },
    );

    test('container dispose closes the http client owned by the engine', () {
      final created = <_RecordingIoHttpClient>[];
      HttpOverrides.runZoned(
        () {
          final container = ProviderContainer(
            overrides: [
              llmProviderProvider.overrideWith((ref) => LlmProvider.openAI),
              apiKeyProvider.overrideWith(
                (ref) => const ApiCredential('sk-openai'),
              ),
              apiBaseUrlProvider.overrideWith(
                (ref) => 'https://api.openai.com/v1',
              ),
            ],
          );
          final engine = container.read(whisperAsrEngineProvider);
          expect(engine, isA<WhisperApiAsrEngine>());
          expect(created, hasLength(1));
          expect(created.single.closed, isFalse);
          container.dispose();
        },
        createHttpClient: (_) {
          final client = _RecordingIoHttpClient();
          created.add(client);
          return client;
        },
      );

      expect(created.single.closed, isTrue);
    });
  });
}
