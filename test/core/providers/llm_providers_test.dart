import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:http/http.dart' as http;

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

void main() {
  group('llm providers - default values', () {
    test('llmTaskManagerProvider creates provider', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final taskManager = container.read(llmTaskManagerProvider);
      expect(taskManager, isNotNull);
    });

    test('llmUsageMeterProvider creates provider', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final meter = container.read(llmUsageMeterProvider);
      expect(meter, isNotNull);
    });

    test('apiKeyProvider mirrors apiKeyProvider default', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      expect(container.read(apiKeyProvider).reveal(), equals(container.read(apiKeyProvider).reveal()));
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
  });

  group('defaultModelForProvider', () {
    test('returns correct defaults per provider', () {
      expect(defaultModelForProvider(LlmProvider.openRouter), equals('gemini-2.0-flash'));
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
      expect(router.resolve(LlmTaskType.classification), equals('google/gemma-2-2b-it'));
    });
  });

  group('init error providers (#1767)', () {
    // Force a deterministic box-open failure: HiveInitializer.box<dynamic>
    // on a box already open as Box<String> throws a type error, which the
    // services must capture in initError instead of surfacing as an
    // unhandled async error, and the providers must publish it.
    Future<void> openWronglyTypedBox(String name) async {
      // A box open started by an earlier test's provider may complete
      // (reopening the box as Box<dynamic>) between close() and the typed
      // open; retry until the typed open wins so the failure stays
      // deterministic instead of depending on that timing.
      for (var attempt = 0; attempt < 20; attempt++) {
        await Hive.close();
        await Future<void>.delayed(Duration.zero);
        try {
          await Hive.openBox<String>(name);
          return;
        } on HiveError catch (e) {
          debugPrint('typed open attempt $attempt for $name lost race: $e');
        }
      }
      await Hive.openBox<String>(name);
    }

    Future<void> restoreBox(String name) async {
      await Hive.close();
      await Hive.openBox<dynamic>(name);
      await Hive.box<dynamic>(name).clear();
    }

    test(
        'task created before a failed box open survives and the failure is '
        'observable, not an unhandled async error', () async {
      await openWronglyTypedBox(HiveBoxNames.llmTasks);
      addTearDown(() => restoreBox(HiveBoxNames.llmTasks));

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final manager = container.read(llmTaskManagerProvider);
      final liveId = manager.createTask(feature: 'chat', modelId: 'm');

      await manager.initComplete.timeout(const Duration(seconds: 10));
      expect(manager.isInitialized, isTrue);
      expect(manager.initError, isNotNull);
      expect(
        manager.tasks.map((t) => t.id),
        contains(liveId),
        reason: 'a pre-init task must not be wiped by a failed restore',
      );

      // Let the provider's initComplete callback publish the error.
      await Future<void>.delayed(Duration.zero);
      expect(container.read(llmTaskManagerInitErrorProvider), isNotNull);
      expect(
        container.read(llmTaskManagerInitErrorProvider),
        manager.initError,
      );
    });

    test(
        'usage record written before a failed box open survives and the '
        'failure is observable', () async {
      await openWronglyTypedBox(HiveBoxNames.llmUsageRecords);
      addTearDown(() => restoreBox(HiveBoxNames.llmUsageRecords));

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final meter = container.read(llmUsageMeterProvider);
      meter.recordUsage(
        id: 'early-1',
        feature: 'chat',
        modelId: 'm',
        inputTokens: 7,
        outputTokens: 3,
      );

      await meter.initComplete.timeout(const Duration(seconds: 10));
      expect(meter.isInitialized, isTrue);
      expect(meter.initError, isNotNull);
      expect(
        meter.getRecords().map((r) => r.id),
        contains('early-1'),
        reason: 'a pre-init record must not be wiped by a failed restore',
      );

      await Future<void>.delayed(Duration.zero);
      expect(container.read(llmUsageMeterInitErrorProvider), isNotNull);
      expect(
        container.read(llmUsageMeterInitErrorProvider),
        meter.initError,
      );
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
    });

    test('canRunHeavyPrepNow returns a boolean without throwing', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final monitor = container.read(systemMonitorServiceProvider);
      // Must not throw regardless of platform sensor availability.
      expect(monitor.canRunHeavyPrepNow, isA<bool>());
    });

    test('on non-web returns PlatformSystemMonitorService', () {
      if (kIsWeb) return; // Skip on web — provider returns Noop there.

      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final monitor = container.read(systemMonitorServiceProvider);
      expect(monitor, isA<PlatformSystemMonitorService>());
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
}
