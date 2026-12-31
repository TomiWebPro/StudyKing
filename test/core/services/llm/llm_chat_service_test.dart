// ignore_for_file: discarded_futures, unawaited_futures
// ignore_for_file: unused_result
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart'
    show DebugPrintCallback, debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/app_runtime_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/core/services/llm/llm_response_cache.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeHttpClient extends http.BaseClient {
  int statusCode = 200;
  Map<String, dynamic> responseBody = {
    'choices': [{'message': {'content': 'Test response'}}]
  };
  int callCount = 0;
  String? lastUrl;
  Map<String, String>? lastHeaders;
  String? lastBody;

  Future<http.Response> Function(http.Request)? handler;
  int closeCount = 0;
  bool get closed => closeCount > 0;

  @override
  void close() {
    closeCount++;
    super.close();
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    callCount++;
    lastUrl = request.url.toString();
    lastHeaders = request.headers;
    if (request is http.Request) {
      lastBody = request.body;
    }

    if (handler != null) {
      final req = request is http.Request
          ? request
          : http.Request(request.method, request.url)
            ..headers.addAll(request.headers);
      final response = await handler!(req);
      return http.StreamedResponse(
        Stream.fromIterable([response.bodyBytes]),
        response.statusCode,
        contentLength: response.contentLength,
        headers: response.headers,
      );
    }

    if (statusCode != 200) {
      return http.StreamedResponse(
        Stream.fromIterable([utf8.encode(jsonEncode(responseBody))]),
        statusCode,
      );
    }
    final responseContent = utf8.encode(jsonEncode(responseBody));
    return http.StreamedResponse(
      Stream.fromIterable([responseContent]),
      statusCode,
    );
  }
}

/// Provider-shaped success response for the capability table: Ollama's
/// `/api/chat` answers with JSON lines, OpenAI-compatible endpoints with
/// either a JSON body or SSE chunks when the request asks for streaming.
http.Response _providerResponse(http.Request request) {
  final isStream = request.body.contains('"stream": true') ||
      request.body.contains('"stream":true');
  if (request.url.path.endsWith('/api/chat')) {
    if (isStream) {
      return http.Response(
        '${jsonEncode({
          'message': {'content': 'local'},
          'done': true,
        })}\n',
        200,
      );
    }
    return http.Response(
      jsonEncode({
        'message': {'content': 'local'},
      }),
      200,
    );
  }
  if (isStream) {
    return http.Response(
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {'content': 'remote'},
          },
        ],
      })}\n'
      'data: [DONE]\n',
      200,
    );
  }
  return http.Response(
    jsonEncode({
      'choices': [
        {
          'message': {'content': 'remote'},
        },
      ],
    }),
    200,
  );
}

/// Fake client that drips the body one byte at a time, like a slow-drip
/// server, so the wall-clock body deadline can be exercised (#3478).
class _SlowDripHttpClient extends http.BaseClient {
  _SlowDripHttpClient({
    required this.chunkCount,
    required this.chunkInterval,
  });

  final int chunkCount;
  final Duration chunkInterval;
  int consumedBytes = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Stream<List<int>> body() async* {
      for (var i = 0; i < chunkCount; i++) {
        await Future<void>.delayed(chunkInterval);
        consumedBytes++;
        yield [0xFF];
      }
    }

    return http.StreamedResponse(
      body(),
      200,
      headers: {'Content-Type': 'image/png'},
    );
  }
}

/// Streams [frame] every [interval], [frames] times (null: forever), then ends
/// with [last]. Records whether the reader cancelled the body.
class _TickingStreamClient extends http.BaseClient {
  _TickingStreamClient(
    this.frame, {
    this.interval = const Duration(milliseconds: 50),
    this.frames,
    this.last = '',
  });

  final String frame;
  final Duration interval;
  final int? frames;
  final String last;
  bool cancelled = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Timer? timer;
    var sent = 0;
    final body = StreamController<List<int>>();
    body
      ..onListen = () {
        timer = Timer.periodic(interval, (_) {
          if (frames != null && sent >= frames!) {
            timer?.cancel();
            body.add(utf8.encode(last));
            unawaited(body.close());
            return;
          }
          sent++;
          body.add(utf8.encode(frame));
        });
      }
      ..onCancel = () {
        cancelled = true;
        timer?.cancel();
      };
    return http.StreamedResponse(body.stream, 200);
  }
}

/// Fake client whose body streams past any sane byte ceiling and records
/// whether the reader cancelled it (#3764).
class _OversizeBodyHttpClient extends http.BaseClient {
  static const int chunkSize = 1024 * 1024;
  static const int chunkCount = 20;
  bool cancelled = false;
  int deliveredChunks = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Stream<List<int>> body() async* {
      try {
        for (var i = 0; i < chunkCount; i++) {
          deliveredChunks++;
          yield List<int>.filled(chunkSize, 0x20);
        }
      } finally {
        cancelled = true;
      }
    }

    return http.StreamedResponse(body(), 200);
  }
}

/// Fake client whose response stream emits provider chunks and then
/// stays open until its subscription is cancelled (#728, #1414).
///
/// With [emitEvery] set, a chunk is re-emitted on that interval so a
/// consumer cancellation can unwind at the next `yield` (a suspended
/// async* generator only observes cancellation when it yields again).
class _GatedStreamHttpClient extends http.BaseClient {
  _GatedStreamHttpClient({String? firstLine, this.emitEvery})
      : firstLine =
            firstLine ??
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n' {
    controller = StreamController<List<int>>(
      onListen: () {
        void emit() {
          if (!controller.isClosed) controller.add(utf8.encode(this.firstLine));
        }

        scheduleMicrotask(emit);
        final every = emitEvery;
        if (every != null) {
          timer = Timer.periodic(every, (_) => emit());
        }
      },
      onCancel: () {
        streamCancelled = true;
        timer?.cancel();
      },
    );
  }

  /// Raw line fed to the provider parser (SSE for OpenAI/OpenRouter, a
  /// JSON line for Ollama).
  final String firstLine;

  /// When non-null, re-emit [firstLine] on this interval until cancelled.
  final Duration? emitEvery;
  Timer? timer;
  final Completer<void> started = Completer<void>();
  bool streamCancelled = false;
  int callCount = 0;
  late final StreamController<List<int>> controller;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    callCount++;
    if (!started.isCompleted) started.complete();
    return http.StreamedResponse(controller.stream, 200);
  }
}

/// Fake client whose send future is completed by the test, so a timeout can
/// be observed while the underlying send is still in flight (#1411).
class _DeferredSendHttpClient extends http.BaseClient {
  final Completer<http.StreamedResponse> _send =
      Completer<http.StreamedResponse>();
  late final StreamController<List<int>> _controller =
      StreamController<List<int>>(
    onCancel: () {
      responseCancelled = true;
    },
  );
  bool responseCancelled = false;
  int callCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    callCount++;
    return _send.future;
  }

  void completeWithOpenStream() {
    _send.complete(http.StreamedResponse(_controller.stream, 200));
  }

  Future<void> closeController() => _controller.close();
}

/// Task manager whose task prelude throws after the task was registered and
/// marked running, reproducing the #1492 leak: without the prelude inside the
/// try/finally, the task would stay `running` forever.
class _ThrowingPreludeTaskManager extends LlmTaskManager {
  int cancelCalls = 0;

  @override
  void startTask(String taskId) {
    super.startTask(taskId);
    throw StateError('task prelude failure');
  }

  @override
  void cancelTask(String taskId) {
    cancelCalls++;
    super.cancelTask(taskId);
  }
}

void main() {
  group('chat stream failure handling (#4216, #4131, #1823)', () {
    const openRouter = LlmConfiguration(
      provider: LlmProvider.openRouter,
      apiKey: 'key',
      requestTimeout: Duration(milliseconds: 200),
    );
    const noRetry = LlmRetryConfig(maxAttempts: 0);

    String delta(String text) => 'data: ${jsonEncode({
          "choices": [
            {"delta": {"content": text}}
          ]
        })}\n\n';

    test('an empty model id is a typed setup error, not answer content',
        () async {
      final client = _FakeHttpClient();
      final service = LlmService(config: openRouter, httpClient: client);

      final events =
          await service.chatStreamEvents(message: 'Hi', modelId: '').toList();

      expect(events.single, isA<LlmStreamSetupError>());
      expect((events.single as LlmStreamSetupError).issue,
          LlmProviderSetupIssue.missingModel);
      expect(client.callCount, 0);
    });

    for (final (name, config, frame) in [
      ('SSE', openRouter, ': keep-alive\n\n'),
      (
        'Ollama',
        const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: '',
          requestTimeout: Duration(milliseconds: 200),
        ),
        '\n'
      ),
    ]) {
      test('$name keep-alives alone do not hold the turn open', () async {
        final client = _TickingStreamClient(frame);
        final taskManager = LlmTaskManager();
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
          retryConfig: noRetry,
        );

        await expectLater(
          service
              .chatStreamEvents(message: 'Hi', modelId: 'm')
              .toList()
              .timeout(const Duration(seconds: 3),
                  onTimeout: () => throw StateError('still streaming')),
          throwsA(isA<TimeoutException>()),
        );
        expect(taskManager.tasks.single.status, LlmTaskStatus.failed);
        expect(client.cancelled, isTrue);
      });
    }

    test('steady data lines may run well past the request timeout', () async {
      final client = _TickingStreamClient(
        delta('a'),
        interval: const Duration(milliseconds: 100),
        frames: 45,
        last: 'data: [DONE]\n\n',
      );
      // 4.5 s of answer against a 1 s request timeout and 4 s stall bound.
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          requestTimeout: Duration(seconds: 1),
        ),
        httpClient: client,
      );

      final text =
          await service.chatStream(message: 'Hi', modelId: 'm').join();

      expect(text, 'a' * 45);
    });

    // The wording is the same in every case: only the code may decide.
    for (final (code, calls) in [
      (503, 2),
      (null, 2),
      (401, 1),
      (402, 1),
      (429, 1),
    ]) {
      test('in-band stream error with code $code makes $calls attempt(s)',
          () async {
        final client = _FakeHttpClient()
          ..handler = (_) async => http.Response(
                'data: ${jsonEncode({
                      "error": {"message": "nope", if (code != null) "code": code}
                    })}\n\n',
                200,
              );
        final service = LlmService(
          config: openRouter,
          httpClient: client,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 1,
            initialDelay: Duration(milliseconds: 1),
          ),
        );

        await expectLater(
          service.chatStreamEvents(message: 'Hi', modelId: 'm').toList(),
          throwsA(anything),
        );
        expect(client.callCount, calls);
      });
    }
  });

  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('llm_chat_test_').path;
    Hive.init(hivePath);
  });

  // These boxes are shared process-wide (see flutter_test_config.dart),
  // so clear them before every test to keep each meter/manager fresh.
  setUp(() async {
    final usageBox = await Hive.openBox(HiveBoxNames.llmUsageRecords);
    await usageBox.clear();
    final tasksBox = await Hive.openBox(HiveBoxNames.llmTasks);
    await tasksBox.clear();
  });

  group('LlmProvider capability', () {
    test('Ollama is keyless and needs no API key', () {
      expect(LlmConfiguration.isKeylessProvider(LlmProvider.ollama), isTrue);
      expect(LlmConfiguration.requiresApiKeyFor(LlmProvider.ollama), isFalse);
      const config = LlmConfiguration(provider: LlmProvider.ollama);
      expect(config.requiresApiKey, isFalse);
      expect(config.canUseProvider, isTrue);
    });

    test('remote providers require an API key', () {
      for (final provider in [
        LlmProvider.openRouter,
        LlmProvider.openAI,
        LlmProvider.custom,
      ]) {
        expect(LlmConfiguration.isKeylessProvider(provider), isFalse,
            reason: '$provider');
        expect(LlmConfiguration.requiresApiKeyFor(provider), isTrue,
            reason: '$provider');
      }
    });
  });

  group('LlmConfiguration', () {
    test('creates with required fields', () {
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'test_key',
      );
      expect(config.provider, LlmProvider.openRouter);
      expect(config.apiKey, 'test_key');
      expect(config.baseUrl, '');
      expect(config.onTokenUsage, isNull);
    });

    test('creates with custom baseUrl', () {
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: 'test_key',
        baseUrl: 'http://localhost:11434',
      );
      expect(config.baseUrl, 'http://localhost:11434');
    });

    test('stores onTokenUsage callback', () {
      int? capturedInput;
      int? capturedOutput;
      String? capturedModel;
      void onUsage(int input, int output, String model) {
        capturedInput = input;
        capturedOutput = output;
        capturedModel = model;
      }

      final config = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
        onTokenUsage: onUsage,
      );
      config.onTokenUsage!(100, 200, 'gpt-4');
      expect(capturedInput, 100);
      expect(capturedOutput, 200);
      expect(capturedModel, 'gpt-4');
    });
  });

  group('LlmProvider', () {
    test('has all expected values', () {
      expect(LlmProvider.values, [
        LlmProvider.openRouter,
        LlmProvider.ollama,
        LlmProvider.openAI,
        LlmProvider.openCodeGo,
        LlmProvider.custom,
      ]);
    });
  });

  group('LlmService', () {
    test('retrying evaluation requests a fresh verdict', () async {
      final client = _FakeHttpClient();
      final cache = LlmResponseCache();
      await cache.init();
      final service = LlmService(
        config: const LlmConfiguration(provider: LlmProvider.openRouter, apiKey: 'test'),
        httpClient: client,
        cache: cache,
      );
      addTearDown(service.dispose);
      for (var i = 0; i < 2; i++) {
        final result = await service.chat(message: 'grade me', feature: 'evaluation', modelId: 'grader');
        expect(result.isSuccess, isTrue);
      }
      expect(client.callCount, 2);
    });

    test('native media requests carry the actual audio and video bytes', () async {
      final client = _FakeHttpClient();
      final service = LlmService(
        config: const LlmConfiguration(provider: LlmProvider.openRouter, apiKey: 'test'),
        httpClient: client,
      );
      addTearDown(service.dispose);
      for (final format in ['mp3', 'wav']) {
        final result = await service.transcribeMedia(modelId: 'media', format: format, bytes: [1,2,3]);
        expect(result.isSuccess, isTrue, reason: format);
        final body = jsonDecode(client.lastBody!);
        final parts = body['messages'].last['content'];
        expect(parts.first['text'], isNot(contains('AQID')));
        expect(parts.last['input_audio'], {'format': format, 'data':'AQID'});
      }
      for (final format in ['mp4', 'webm']) {
        final result = await service.transcribeMedia(modelId: 'media', format: format, bytes: [1,2,3]);
        expect(result.isSuccess, isTrue, reason: format);
        final body = jsonDecode(client.lastBody!);
        final parts = body['messages'].last['content'];
        expect(parts.first['text'], isNot(contains('AQID')));
        expect(parts.last['video_url']['url'], 'data:video/$format;base64,AQID');
      }
    });

    test('unsupported audio containers fail typed with zero provider calls', () async {
      final client = _FakeHttpClient();
      final service = LlmService(
        config: const LlmConfiguration(provider: LlmProvider.openRouter, apiKey: 'test'),
        httpClient: client,
      );
      addTearDown(service.dispose);
      // Everything the upload picker or the recorder can produce beyond the
      // chat-completions allow-list: m4a/ogg from the picker, aac/flac/opus
      // from the extractor.
      for (final format in ['m4a', 'ogg', 'aac', 'flac', 'opus']) {
        final result = await service.transcribeMedia(modelId: 'media', format: format, bytes: [1,2,3]);
        expect(result.isFailure, isTrue, reason: format);
        expect(result.error, contains(format), reason: format);
      }
      expect(client.callCount, 0);
    });

    test('defaultSystemPrompt is defined', () {
      expect(LlmService.defaultSystemPromptForLocale('en'), isNotEmpty);
    });

    test('dispose closes the http client exactly once (#769)', () {
      final client = _FakeHttpClient();
      final service = LlmService(
        config: const LlmConfiguration(provider: LlmProvider.openRouter),
        httpClient: client,
      );

      service.dispose();
      service.dispose();

      expect(client.closed, isTrue);
      expect(client.closeCount, 1);
    });

    group('testConnection (#205)', () {
      test('allowed https endpoint returns the measured latency', () async {
        final client = _FakeHttpClient();
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
            baseUrl: 'https://openrouter.ai/api/v1',
            model: 'test-model',
          ),
          httpClient: client,
        );
        addTearDown(service.dispose);

        final result = await service.testConnection();

        expect(result.isSuccess, isTrue);
        expect(result.data, isA<int>());
        expect(client.callCount, 1);
        expect(client.lastUrl,
            'https://openrouter.ai/api/v1/chat/completions');
        expect(client.lastHeaders!['Authorization'], 'Bearer test-key');
      });

      test('http endpoint is rejected before any request carries the key',
          () async {
        final client = _FakeHttpClient();
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
            baseUrl: 'http://evil.example',
          ),
          httpClient: client,
        );
        addTearDown(service.dispose);

        final result = await service.testConnection();

        expect(result.isFailure, isTrue);
        expect(result.error, 'Blocked endpoint: http://evil.example');
        expect(client.callCount, 0,
            reason: 'the key must never reach a disallowed host');
      });

      test('ollama may probe http on localhost', () async {
        final client = _FakeHttpClient();
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            baseUrl: 'http://localhost:11434',
          ),
          httpClient: client,
        );
        addTearDown(service.dispose);

        final result = await service.testConnection();

        expect(result.isSuccess, isTrue);
        expect(client.lastUrl, 'http://localhost:11434/api/chat');
        expect(client.lastHeaders!.containsKey('Authorization'), isFalse);
      });

      test('non-200 response reports the status code', () async {
        final client = _FakeHttpClient()..statusCode = 401;
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
            baseUrl: 'https://openrouter.ai/api/v1',
          ),
          httpClient: client,
        );
        addTearDown(service.dispose);

        final result = await service.testConnection();

        expect(result.isFailure, isTrue);
        expect(result.error, 'HTTP 401');
      });
    });

    // #3692: the endpoint guard validates only the first URL, so a redirect
    // from the provider must never be followed to an unvalidated host.
    test('a provider redirect is surfaced, not followed (#3692)', () async {
      final client = _FakeHttpClient();
      final attempted = <http.Request>[];
      client.handler = (request) async {
        attempted.add(request);
        if (request.followRedirects) {
          // Emulate package:http/IOClient following the 302.
          attempted.add(
            http.Request('GET', Uri.parse('http://127.0.0.1:8080/admin')),
          );
        }
        return http.Response(
          '',
          302,
          headers: {'location': 'http://127.0.0.1:8080/admin'},
        );
      };
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'test',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      final result = await service.chat(message: 'hello', modelId: 'm');

      expect(result.isFailure, isTrue);
      expect(
        attempted,
        hasLength(1),
        reason: 'exactly one request, to the validated provider host',
      );
      expect(attempted.single.url.host, isNot('127.0.0.1'));
    });

    test('chat with empty API key returns failure', () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: '',
      );
      final client = _FakeHttpClient();
      final service = LlmService(config: config, httpClient: client);

      final result = await service.chat(
        message: 'Hello',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('API key is empty'));
      expect(client.callCount, 0);
    });

    test('chat with unsupported locale returns failure instead of throwing',
        () async {
      // Belt-and-braces (#1921): the locale boundary sanitises persisted
      // values, but a direct caller can still pass an unknown tag. chat()
      // must convert the lookupAppLocalizations throw into a Result failure.
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: '',
      );
      final client = _FakeHttpClient();
      final service = LlmService(config: config, httpClient: client);

      final result = await service.chat(
        message: 'Hello',
        modelId: 'llama3',
        localeName: 'zz',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('zz'));
      expect(client.callCount, 0);
    });

    test('unsupported stream locale is terminal unless a prompt is supplied (#3439)',
        () async {
      final client = _FakeHttpClient();
      client.responseBody = {
        'message': {'content': 'Hello'},
        'done': true,
      };
      final service = LlmService(
        config: const LlmConfiguration(provider: LlmProvider.ollama, apiKey: ''),
        httpClient: client,
      );
      final events = await service.chatStreamEvents(
        message: 'Hi',
        modelId: 'llama3',
        localeName: 'zz',
      ).toList();
      expect(events.single, isA<LlmStreamLocaleError>());
      expect((events.single as LlmStreamLocaleError).localeName, 'zz');
      expect(await service.chatStream(
        message: 'Hi',
        modelId: 'llama3',
        localeName: 'zz',
      ).toList(), isEmpty);
      expect(client.callCount, 0);

      final explicit = await service.chatStreamEvents(
        message: 'Hi',
        modelId: 'llama3',
        localeName: 'zz',
        systemPrompt: 'Use the supplied prompt.',
      ).toList();
      expect((explicit.first as LlmStreamContent).text, 'Hello');
      expect(explicit.last, isA<LlmStreamDone>());
      expect(client.callCount, 1);
    });

    test('chat with a boundary-resolved region variant locale succeeds',
        () async {
      // es-MX resolves to es at the locale boundary, so the value handed to
      // chat() is a supported language code and the call goes through.
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: '',
      );
      final client = _FakeHttpClient();
      client.responseBody = {
        'message': {'content': 'Hola'},
      };
      final service = LlmService(config: config, httpClient: client);

      final result = await service.chat(
        message: 'Hola',
        modelId: 'llama3',
        localeName: 'es',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 'Hola');
      expect(client.callCount, 1);
    });

    test('chatStream with empty API key throws a setup error, not content',
        () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: '',
      );
      final client = _FakeHttpClient();
      final service = LlmService(config: config, httpClient: client);

      await expectLater(
        service.chatStream(
          message: 'Hello',
          modelId: 'test-model',
        ),
        emitsError(
          isA<LlmSetupException>().having(
            (e) => e.reason,
            'reason',
            LlmSetupReason.apiKeyMissing,
          ),
        ),
      );
      expect(client.callCount, 0);
    });

    test('chatStream with empty model id throws a setup error, not content',
        () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );
      final client = _FakeHttpClient();
      final service = LlmService(config: config, httpClient: client);

      await expectLater(
        service.chatStream(message: 'Hello', modelId: ''),
        emitsError(
          isA<LlmSetupException>().having(
            (e) => e.reason,
            'reason',
            LlmSetupReason.modelMissing,
          ),
        ),
      );
      expect(client.callCount, 0);
    });

    test('chat with empty API key proceeds for keyless Ollama provider', () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: '',
      );
      final client = _FakeHttpClient();
      client.responseBody = {
        'message': {'content': 'Ollama says hi'},
      };
      final service = LlmService(config: config, httpClient: client);

      final result = await service.chat(
        message: 'Hi',
        modelId: 'llama3',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 'Ollama says hi');
      expect(client.callCount, 1);
      expect(client.lastUrl, contains('/api/chat'));
    });

    test('chatStream with empty API key proceeds for keyless Ollama provider',
        () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: '',
      );
      final client = _FakeHttpClient();
      client.responseBody = {
        'message': {'content': 'Hello'},
        'done': true,
      };
      final service = LlmService(config: config, httpClient: client);

      final chunks = await service.chatStream(
        message: 'Hi',
        modelId: 'llama3',
      ).toList();

      expect(chunks.join(), contains('Hello'));
      expect(client.callCount, 1);
    });

    test('chat with OpenRouter calls API and returns content', () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'test-key',
      );
      final client = _FakeHttpClient();
      client.responseBody = {
        'choices': [{'message': {'content': 'Hello from AI'}}],
        'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
      };
      final service = LlmService(config: config, httpClient: client);

      final result = await service.chat(
        message: 'Hi',
        modelId: 'openai/gpt-4o',
      );

      expect(result.data, 'Hello from AI');
      expect(client.callCount, 1);
      expect(client.lastUrl, contains('/chat/completions'));
      expect(client.lastHeaders, containsPair('Authorization', 'Bearer test-key'));
    });

    test('chat rejects a provider body past the byte ceiling', () async {
      final client = _OversizeBodyHttpClient();
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'test-key',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      final result = await service.chat(message: 'Hi', modelId: 'test-model');

      expect(result.isFailure, isTrue);
      expect(result.errorKind, ResultErrorKind.responseTooLarge);
      expect(client.deliveredChunks, lessThan(_OversizeBodyHttpClient.chunkCount));
      expect(client.cancelled, isTrue);
    });

    test('chat returns failure on non-200 status code', () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'test-key',
      );
      final client = _FakeHttpClient();
      client.statusCode = 400;
      client.responseBody = {'error': 'Bad request'};
      final service = LlmService(config: config, httpClient: client);

      final result = await service.chat(message: 'Hi', modelId: 'test-model');
      expect(result.isFailure, isTrue);
    });

    test('uses OpenAI provider correctly', () async {
      final config = const LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'sk-test',
      );
      final client = _FakeHttpClient();
      final service = LlmService(config: config, httpClient: client);

      await service.chat(message: 'Hello', modelId: 'gpt-4');

      expect(client.callCount, 1);
      expect(client.lastHeaders, containsPair('Authorization', 'Bearer sk-test'));
    });

    group('chat', () {
      test('returns failure when apiKey is empty', () async {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: '',
        );
        final service = LlmService(config: config);
        final result = await service.chat(
          message: 'Hello',
          modelId: 'test-model',
        );
        expect(result.isFailure, isTrue);
      });

      test('calls OpenRouter provider successfully', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/chat/completions');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['model'], 'openrouter-model');
          expect(body['messages'], isA<List>());
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OpenRouter response'}}
              ],
              'usage': {'prompt_tokens': 10, 'completion_tokens': 20},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'test_key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Test message',
          modelId: 'openrouter-model',
        );
        expect(result.data, 'OpenRouter response');
      });

      test('calls Ollama provider successfully', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/chat');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['model'], 'ollama-model');
          expect(body['stream'], isFalse);
          expect(body['messages'].first['role'], 'system');
          return http.Response(
            jsonEncode({
              'message': {'content': 'Ollama response'},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hi',
          modelId: 'ollama-model',
        );
        expect(result.data, 'Ollama response');
      });

      test('calls Ollama with custom baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-ollama.local');
          expect(request.url.port, 8080);
          return http.Response(
            jsonEncode({
              'message': {'content': 'Custom Ollama'}
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
          baseUrl: 'https://my-ollama.local:8080',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hi',
          modelId: 'model',
        );
        expect(result.data, 'Custom Ollama');
      });

      test('calls OpenAI provider successfully', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          expect(request.url.host, 'api.openai.com');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OpenAI response'}}
              ],
              'usage': {'prompt_tokens': 5, 'completion_tokens': 10},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'openai_key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hello',
          modelId: 'gpt-4',
        );
        expect(result.data, 'OpenAI response');
      });

      test('calls OpenAI with custom baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-openai.local');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Custom OpenAI'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
          baseUrl: 'https://my-openai.local/v1',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hi',
          modelId: 'gpt-4',
        );
        expect(result.data, 'Custom OpenAI');
      });

      test('returns failure on OpenRouter API error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Not Found', 404);

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(message: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
      });

      test('returns failure on Ollama API error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Server Error', 500);

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(message: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
      });

      test('returns failure on OpenAI API error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Unauthorized', 401);

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(message: 'Hi', modelId: 'gpt-4');
        expect(result.isFailure, isTrue);
      });

      test('uses ConversationMemory history', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages[0]['role'], 'system');
          expect(messages[1]['role'], 'user');
          expect(messages[2]['role'], 'user');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'With memory'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final memory = ConversationMemory(maxTurns: 5);
        memory.addMessage('user', 'Previous message');
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'New message',
          modelId: 'm',
          memory: memory,
        );
        expect(result.data, 'With memory');
      });

      test('uses history list', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages[0]['role'], 'system');
          expect(messages[1]['role'], 'assistant');
          expect(messages[1]['content'], 'Earlier reply');
          expect(messages[2]['role'], 'user');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'From history'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'User msg',
          modelId: 'm',
          history: [{'role': 'assistant', 'content': 'Earlier reply'}],
        );
        expect(result.data, 'From history');
      });

      // #385: callers persist the user turn before building history and then
      // pass the same text as `message`; the request must carry it once.
      test('memory already ending with the current turn sends it once',
          () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          final currentTurn = messages
              .where((m) => m['role'] == 'user' && m['content'] == 'Hello')
              .toList();
          expect(currentTurn, hasLength(1));
          // system + previous question + previous answer + one Hello
          expect(messages.length, 4);
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Once'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final memory = ConversationMemory(maxTurns: 5);
        await memory.addMessage('user', 'Previous question');
        await memory.addMessage('assistant', 'Previous answer');
        await memory.addMessage('user', 'Hello');
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hello',
          modelId: 'm',
          memory: memory,
        );
        expect(result.data, 'Once');
      });

      test('history already ending with the current turn sends it once',
          () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 2); // system + one user turn
          expect(messages.where((m) => m['role'] == 'user'), hasLength(1));
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Deduped'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hello',
          modelId: 'm',
          history: [{'role': 'user', 'content': 'Hello'}],
        );
        expect(result.data, 'Deduped');
      });

      test('uses custom system prompt', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages[0]['content'], 'Custom prompt');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Custom response'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hi',
          modelId: 'm',
          systemPrompt: 'Custom prompt',
        );
        expect(result.data, 'Custom response');
      });
    });

    group('chatWithImage', () {
      test('sends OpenRouter an image_url content part, not base64 text',
          () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          final user = messages.last as Map<String, dynamic>;
          final content = user['content'] as List;
          expect(content.first['type'], 'text');
          expect(content.first['text'], 'What is this?');
          expect(content.last['type'], 'image_url');
          expect(
            content.last['image_url']['url'],
            'data:image/png;base64,AAAA',
          );
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'seen'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'vision',
          imageDataUrl: 'data:image/png;base64,AAAA',
        );
        expect(result.data, 'seen');
      });

      test('sends Ollama raw base64 in the images array', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          final user = messages.last as Map<String, dynamic>;
          expect(user['content'], 'What is this?');
          expect(user['images'], ['AAAA']);
          return http.Response(
            jsonEncode({
              'message': {'content': 'seen'},
              'prompt_eval_count': 1,
              'eval_count': 1,
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: '',
          baseUrl: 'http://localhost:11434',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'data:image/png;base64,AAAA',
        );
        expect(result.data, 'seen');
      });

      test('fetches an http(s) image for Ollama instead of dropping it (#2426)',
          () async {
        final client = _FakeHttpClient();
        final imageBytes = utf8.encode('fake-image-bytes');
        client.handler = (request) async {
          if (request.method == 'GET') {
            expect(
              request.url.toString(),
              'https://example.com/student-work.png',
            );
            return http.Response.bytes(imageBytes, 200,
                headers: {'Content-Type': 'image/png'});
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          expect(user['images'], [base64Encode(imageBytes)]);
          return http.Response(
            jsonEncode({
              'message': {'content': 'seen'},
              'prompt_eval_count': 1,
              'eval_count': 1,
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: '',
          baseUrl: 'http://localhost:11434',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          // Stub DNS: the SsrfGuard must see a public address without network.
          hostResolver: (_) async => [InternetAddress('93.184.216.34')],
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava-remote',
          imageDataUrl: 'https://example.com/student-work.png',
        );
        expect(result.data, 'seen');
      });

      test(
          'fails instead of sending a text-only prompt when the image cannot be fetched (#2426)',
          () async {
        final client = _FakeHttpClient();
        var chatPosts = 0;
        client.handler = (request) async {
          if (request.method == 'GET') {
            return http.Response('not found', 404);
          }
          chatPosts++;
          return http.Response(
            jsonEncode({'message': {'content': 'should not be reached'}}),
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: '',
          baseUrl: 'http://localhost:11434',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          hostResolver: (_) async => [InternetAddress('93.184.216.34')],
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava-missing',
          imageDataUrl: 'https://example.com/missing.png',
        );

        expect(result.isFailure, isTrue);
        expect(chatPosts, 0,
            reason: 'no request may claim an image that is not attached');
      });
    });

    group('chatStream', () {
      test('throws a setup error when apiKey is empty', () async {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: '',
        );
        final service = LlmService(config: config);
        final stream = service.chatStream(
          message: 'Hello',
          modelId: 'm',
        );
        await expectLater(stream, emitsError(isA<LlmSetupException>()));
      });
    });

    group('provider setup stream (#1904)', () {
      test('chatStreamEvents emits a typed setup error, not English text',
          () async {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: '',
        );
        final service = LlmService(config: config);

        final events = await service
            .chatStreamEvents(message: 'Hello', modelId: 'm')
            .toList();

        expect(events, hasLength(1));
        expect(events.single, isA<LlmStreamSetupError>());
        expect(
          (events.single as LlmStreamSetupError).issue,
          LlmProviderSetupIssue.missingApiKey,
        );
      });

      test('custom provider without base URL emits missingCustomBaseUrl',
          () async {
        const config = LlmConfiguration(
          provider: LlmProvider.custom,
          apiKey: 'key',
          baseUrl: '',
        );
        final service = LlmService(config: config);

        final events = await service
            .chatStreamEvents(message: 'Hello', modelId: 'm')
            .toList();

        expect(events, hasLength(1));
        expect(
          (events.single as LlmStreamSetupError).issue,
          LlmProviderSetupIssue.missingCustomBaseUrl,
        );
      });

      test('chatStream fails typed for the setup error, not as answer text',
          () async {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: '',
        );
        final service = LlmService(config: config);

        // #1824: the plain-text view has no typed channel, so it must fail
        // with the typed setup error instead of yielding the setup prompt as
        // model output that callers would persist and speak. The UI localizes
        // LlmSetupException at the boundary (#1904).
        await expectLater(
          service.chatStream(message: 'Hello', modelId: 'm', localeName: 'es'),
          emitsError(
            isA<LlmSetupException>().having(
              (e) => e.reason,
              'reason',
              LlmSetupReason.apiKeyMissing,
            ),
          ),
        );
      });

      test('every setup issue has localized text in en and es', () {
        for (final locale in const [Locale('en'), Locale('es')]) {
          final l10n = lookupAppLocalizations(locale);
          for (final issue in LlmProviderSetupIssue.values) {
            expect(
              issue.localizedMessage(l10n),
              isNotEmpty,
              reason: '$issue has no text for ${locale.languageCode}',
            );
          }
        }
      });
    });

    group('chatStream with image (#2427)', () {
      test('sends OpenRouter an image_url content part, not base64 text',
          () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          final content = user['content'] as List;
          expect(content.first['type'], 'text');
          expect(content.first['text'], isNot(contains('AAAA')));
          expect(content.last['type'], 'image_url');
          expect(
            content.last['image_url']['url'],
            'data:image/png;base64,AAAA',
          );
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "seen"}}]})}\n'
            'data: [DONE]\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final chunks = await service.chatStream(
          message: 'What is this?',
          modelId: 'vision-stream-or',
          imageDataUrl: 'data:image/png;base64,AAAA',
        ).toList();
        expect(chunks.join(), 'seen');
      });

      test('sends Ollama the image in the images array', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          expect(user['content'], 'What is this?');
          expect(user['images'], ['AAAA']);
          return http.Response(
            '${jsonEncode({"message": {"content": "seen"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: '',
          baseUrl: 'http://localhost:11434',
        );
        final service = LlmService(config: config, httpClient: client);
        final chunks = await service.chatStream(
          message: 'What is this?',
          modelId: 'llava-stream',
          imageDataUrl: 'data:image/png;base64,AAAA',
        ).toList();
        expect(chunks.join(), 'seen');
      });
    });

    group('guarded image resolution (#2426)', () {
      const ollamaConfig = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: '',
        baseUrl: 'http://localhost:11434',
      );
      const openRouterConfig = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      const openAIConfig = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );

      Future<List<InternetAddress>> publicHost(String host) async =>
          [InternetAddress('93.184.216.34')];

      http.Response ollamaOk() => http.Response(
            jsonEncode({
              'message': {'content': 'seen'},
              'prompt_eval_count': 1,
              'eval_count': 1,
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );

      test('blocks private hosts before any request is sent', () async {
        final client = _FakeHttpClient();
        var requests = 0;
        client.handler = (_) async {
          requests++;
          return http.Response('', 200);
        };
        final service = LlmService(config: ollamaConfig, httpClient: client);
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'https://10.0.0.5/student-work.png',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('blockedHost'));
        expect(requests, 0, reason: 'a blocked host must never be dialed');
      });

      test('rejects plain-http image URLs (https only)', () async {
        final client = _FakeHttpClient();
        var requests = 0;
        client.handler = (_) async {
          requests++;
          return http.Response('', 200);
        };
        final service = LlmService(config: ollamaConfig, httpClient: client);
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'http://example.com/student-work.png',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('invalidUrl'));
        expect(requests, 0);
      });

      test('rejects malformed data URLs', () async {
        final service = LlmService(
          config: ollamaConfig,
          httpClient: _FakeHttpClient(),
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'data:image/png,notbase64',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('invalidUrl'));
      });

      test('rejects an inline data URL over the 10MB ceiling before decoding',
          () async {
        final oversized =
            'data:image/png;base64,${'A' * (4 * ((10 * 1024 * 1024 + 2) ~/ 3))}';
        final service = LlmService(
          config: ollamaConfig,
          httpClient: _FakeHttpClient(),
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: oversized,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('tooLarge'));
      });

      test('OpenAI-compatible path gets the payload fetched exactly once',
          () async {
        final client = _FakeHttpClient();
        final imageBytes = utf8.encode('resolved-image');
        var gets = 0;
        client.handler = (request) async {
          if (request.method == 'GET') {
            gets++;
            expect(request.url.toString(), 'https://example.com/a.png');
            return http.Response.bytes(imageBytes, 200,
                headers: {'Content-Type': 'image/png'});
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          final content = user['content'] as List;
          expect(
            content.last['image_url']['url'],
            'data:image/png;base64,${base64Encode(imageBytes)}',
            reason: 'both provider families must see the same resolved payload',
          );
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'seen'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        final service = LlmService(
          config: openRouterConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'vision',
          imageDataUrl: 'https://example.com/a.png',
        );
        expect(result.data, 'seen');
        expect(gets, 1, reason: 'the image is fetched at most once');
      });

      test('rejects a remote image over the 10MB ceiling', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response.bytes(
              Uint8List(10 * 1024 * 1024 + 1),
              200,
              headers: {'Content-Type': 'image/png'},
            );
        final service = LlmService(
          config: ollamaConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'https://example.com/huge.png',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('tooLarge'));
      });

      test('aborts a slow-drip remote image at the wall-clock deadline',
          () async {
        // One byte every 5ms: each gap is far below the per-chunk timeout,
        // so only the wall-clock deadline can stop the read.
        final client = _SlowDripHttpClient(
          chunkCount: 1000,
          chunkInterval: const Duration(milliseconds: 5),
        );
        final service = LlmService(
          config: openRouterConfig,
          httpClient: client,
          hostResolver: publicHost,
          imageBodyChunkTimeout: const Duration(seconds: 1),
          imageBodyDeadline: const Duration(milliseconds: 50),
          // Tiny backoff: four aborted attempts otherwise spend ~7s asleep.
          retryConfig: const LlmRetryConfig(
            initialDelay: Duration(milliseconds: 1),
          ),
        );

        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'vision',
          imageDataUrl: 'https://example.com/slow-drip.png',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('fetchFailed'));
        expect(result.error, contains('deadline'));
        // Cut off on every attempt (retries included) instead of consuming
        // the whole 1000-chunk body: 4 attempts x 1000 chunks without the
        // deadline.
        expect(client.consumedBytes, lessThan(1000));
      });

      test('rejects a non-image remote payload', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async =>
            http.Response('hello', 200, headers: {'Content-Type': 'text/plain'});
        final service = LlmService(
          config: ollamaConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'https://example.com/not-an-image.txt',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('unsupportedType'));
      });

      test('re-validates every redirect hop with SsrfGuard', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
              '',
              302,
              headers: {'Location': 'https://10.0.0.5/internal.png'},
            );
        final service = LlmService(
          config: ollamaConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'https://example.com/redirect-me.png',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('blockedHost'));
        expect(client.callCount, 1,
            reason: 'the redirect target must be validated before dialing it');
      });

      test('follows an https redirect to another public host', () async {
        final client = _FakeHttpClient();
        final imageBytes = utf8.encode('redirected-image');
        client.handler = (request) async {
          if (request.method == 'GET') {
            if (request.url.host == 'example.com') {
              return http.Response('', 302,
                  headers: {'Location': 'https://cdn.example.net/b.png'});
            }
            expect(request.url.toString(), 'https://cdn.example.net/b.png');
            return http.Response.bytes(imageBytes, 200,
                headers: {'Content-Type': 'image/png'});
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          expect(user['images'], [base64Encode(imageBytes)]);
          return ollamaOk();
        };
        final service = LlmService(
          config: ollamaConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'https://example.com/redirect.png',
        );
        expect(result.data, 'seen');
      });

      test('sniffs the image type from the bytes when the header lies',
          () async {
        final client = _FakeHttpClient();
        final pngBytes = Uint8List.fromList(
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4],
        );
        client.handler = (request) async {
          if (request.method == 'GET') {
            return http.Response.bytes(pngBytes, 200,
                headers: {'Content-Type': 'text/plain'});
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          final content = user['content'] as List;
          expect(
            content.last['image_url']['url'],
            startsWith('data:image/png;base64,'),
          );
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'seen'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        final service = LlmService(
          config: openRouterConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'vision',
          imageDataUrl: 'https://example.com/mislabeled.png',
        );
        expect(result.data, 'seen');
      });

      test('stream path resolves a remote image for Ollama', () async {
        final client = _FakeHttpClient();
        final imageBytes = utf8.encode('streamed-image');
        client.handler = (request) async {
          if (request.method == 'GET') {
            return http.Response.bytes(imageBytes, 200,
                headers: {'Content-Type': 'image/png'});
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          expect(user['images'], [base64Encode(imageBytes)]);
          return http.Response(
            '${jsonEncode({"message": {"content": "seen"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
            200,
          );
        };
        final service = LlmService(
          config: ollamaConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final chunks = await service
            .chatStream(
              message: 'What is this?',
              modelId: 'llava-stream',
              imageDataUrl: 'https://example.com/student-work.png',
            )
            .toList();
        expect(chunks.join(), 'seen');
      });

      test('rejects an unsupported inline image type', () async {
        final service = LlmService(
          config: ollamaConfig,
          httpClient: _FakeHttpClient(),
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'data:text/plain;base64,AAAA',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('unsupportedType'));
      });

      test('sniffs webp from magic bytes when no content-type is present',
          () async {
        final client = _FakeHttpClient();
        final webpBytes = Uint8List.fromList([
          ...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits, 1, 2, 3,
        ]);
        client.handler = (request) async {
          if (request.method == 'GET') {
            return http.Response.bytes(webpBytes, 200);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final user = (body['messages'] as List).last as Map<String, dynamic>;
          final content = user['content'] as List;
          expect(
            content.last['image_url']['url'],
            startsWith('data:image/webp;base64,'),
          );
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'seen'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        final service = LlmService(
          config: openRouterConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'vision',
          imageDataUrl: 'https://example.com/student-work.webp',
        );
        expect(result.data, 'seen');
      });

      test('reports a fetch exception as a named failure', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw const SocketException('boom');
        final service = LlmService(
          config: ollamaConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'llava',
          imageDataUrl: 'https://example.com/student-work.png',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('fetchFailed'));
      });

      test('stream fails instead of sending an unattached image', () async {
        for (final config in [ollamaConfig, openRouterConfig, openAIConfig]) {
          final client = _FakeHttpClient();
          client.handler = (_) async => http.Response('not found', 404);
          final service = LlmService(
            config: config,
            httpClient: client,
            hostResolver: publicHost,
          );
          await expectLater(
            service
                .chatStream(
                  message: 'What is this?',
                  modelId: 'vision-stream',
                  imageDataUrl: 'https://example.com/missing.png',
                )
                .toList(),
            throwsA(isA<Exception>()),
            reason: 'provider ${config.provider} must fail, not send a '
                'prompt claiming an unattached image',
          );
        }
      });

      test('OpenAI-compatible chat path fails when the image is rejected',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('not found', 404);
        final service = LlmService(
          config: openRouterConfig,
          httpClient: client,
          hostResolver: publicHost,
        );
        final result = await service.chatWithImage(
          message: 'What is this?',
          modelId: 'vision',
          imageDataUrl: 'https://example.com/missing.png',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('fetchFailed'));
      });
    });

    group('task manager integration', () {
      test('creates and starts task on chat', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OK'}}
              ],
              'usage': {'prompt_tokens': 5, 'completion_tokens': 10},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        await service.chat(message: 'Hi', modelId: 'm', feature: 'test-feature');
        expect(taskManager.tasks.length, 1);
        expect(taskManager.tasks.first.feature, 'test-feature');
      });

      test('marks task as failed on error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Error', 400);

        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final result = await service.chat(message: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
        expect(taskManager.tasks.length, 1);
        expect(taskManager.tasks.first.status, LlmTaskStatus.failed);
      });

      test('insecure base URL leaves no running task (#1492)', () async {
        final client = _FakeHttpClient();
        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          baseUrl: 'http://insecure.example',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final result = await service.chat(message: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(taskManager.tasks, hasLength(1));
        expect(taskManager.tasks.single.status, isNot(LlmTaskStatus.running));
      });

      test('a throwing task prelude never leaves the task running (#1492)',
          () async {
        final client = _FakeHttpClient();
        final taskManager = _ThrowingPreludeTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final result = await service.chat(message: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(taskManager.tasks, hasLength(1),
            reason: 'the task was registered before the prelude threw');
        expect(taskManager.tasks.single.status, LlmTaskStatus.failed,
            reason: 'the catch must finalize a task whose prelude threw');
      });
    });

    group('usage meter integration', () {
      test('records usage on successful chat', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OK'}}
              ],
              'usage': {
                'prompt_tokens': 10,
                'completion_tokens': 20,
                // The form OpenAI and OpenRouter send (#2695).
                'prompt_tokens_details': {'cached_tokens': 4},
              },
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );

        await service.chat(
          message: 'Hi',
          modelId: 'gpt-4',
          feature: 'conversation_intent',
        );
        expect(usageMeter.getRecords().length, 1);
        expect(usageMeter.getRecords().single.taskType, 'classification');
        expect(usageMeter.getRecords().first.inputTokens, 10);
        expect(usageMeter.getRecords().first.outputTokens, 20);
        expect(usageMeter.getRecords().first.cachedInputTokens, 4);
      });

      test('200 with null content meters the call and returns a failure (#1834)',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': null}
                }
              ],
              'usage': {'prompt_tokens': 10, 'completion_tokens': 20},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        // OpenRouter is the path named in #1834 (_callOpenRouter).
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );

        final result = await service.chat(
          message: 'Hi',
          modelId: 'gpt-4',
          feature: 'null-content',
        );

        // A refusal/content-filtered 200 is a billed call, never a
        // successful empty answer.
        expect(result.isFailure, isTrue);
        expect(usageMeter.getRecords(), hasLength(1));
        expect(usageMeter.getRecords().first.inputTokens, 10);
        expect(usageMeter.getRecords().first.outputTokens, 20);
        // Not transient: the call must not be retried.
        expect(client.callCount, 1);
      });

      test('200 with an empty choices list does not throw (#1834)', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': <Map<String, dynamic>>[],
              'usage': {'prompt_tokens': 3, 'completion_tokens': 0},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        // OpenRouter is the path named in #1834 (_callOpenRouter).
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );

        final result = await service.chat(
          message: 'Hi',
          modelId: 'gpt-4',
          feature: 'empty-choices',
        );

        expect(result.isFailure, isTrue);
        expect(usageMeter.getRecords(), hasLength(1));
      });

      test('OpenAI path meters and fails on null content too (#1834)',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': null}
                }
              ],
              'usage': {'prompt_tokens': 4, 'completion_tokens': 6},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );

        final result = await service.chat(
          message: 'Hi',
          modelId: 'gpt-4',
          feature: 'openai-null-content',
        );

        expect(result.isFailure, isTrue);
        expect(usageMeter.getRecords(), hasLength(1));
        expect(usageMeter.getRecords().first.outputTokens, 6);
      });
    });

    group('token usage callback (onTokenUsage)', () {
      test('calls onTokenUsage when usage data is present', () async {
        int? capturedInput;
        int? capturedOutput;
        String? capturedModel;

        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OK'}}
              ],
              'usage': {'prompt_tokens': 15, 'completion_tokens': 25},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          onTokenUsage: (input, output, model) {
            capturedInput = input;
            capturedOutput = output;
            capturedModel = model;
          },
        );
        final service = LlmService(config: config, httpClient: client);
        await service.chat(message: 'Hi', modelId: 'claude-3');

        expect(capturedInput, 15);
        expect(capturedOutput, 25);
        expect(capturedModel, 'claude-3');
      });
    });

    group('token usage listener registry (#888)', () {
      LlmService serviceWithUsageClient(_FakeHttpClient client) {
        client.handler = (_) async => http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'OK'}},
            ],
            'usage': {'prompt_tokens': 10, 'completion_tokens': 20},
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
        return LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
        );
      }

      test(
        'session-scoped listeners each count only their own calls; '
        'unscoped listeners count every call',
        () async {
          final service = serviceWithUsageClient(_FakeHttpClient());
          var aTotal = 0;
          var bTotal = 0;
          var unscopedTotal = 0;
          service.addTokenUsageListener(
            (input, output, model) => aTotal += input + output,
            sessionId: 'session-a',
          );
          service.addTokenUsageListener(
            (input, output, model) => bTotal += input + output,
            sessionId: 'session-b',
          );
          service.addTokenUsageListener(
            (input, output, model) => unscopedTotal += input + output,
          );

          await service.chat(
            message: 'Hi',
            modelId: 'm',
            sessionId: 'session-a',
          );
          await service.chat(
            message: 'Hi',
            modelId: 'm',
            sessionId: 'session-b',
          );
          // A background call with no session attributes to neither
          // session-scoped listener (previously the last-registered
          // ConversationManager absorbed it).
          await service.chat(message: 'Hi', modelId: 'm');

          expect(aTotal, 30);
          expect(bTotal, 30);
          expect(unscopedTotal, 90);
        },
      );

      test('removed listeners no longer receive callbacks', () async {
        final service = serviceWithUsageClient(_FakeHttpClient());
        var total = 0;
        void listener(int input, int output, String model) {
          total += input + output;
        }

        final remove = service.addTokenUsageListener(
          listener,
          sessionId: 'session-a',
        );
        remove();
        service.addTokenUsageListener(listener, sessionId: 'session-a');
        service.removeTokenUsageListener(listener);

        await service.chat(
          message: 'Hi',
          modelId: 'm',
          sessionId: 'session-a',
        );
        expect(total, 0);
      });

      test('dispose clears listeners so nothing is notified afterwards',
          () async {
        final service = serviceWithUsageClient(_FakeHttpClient());
        var total = 0;
        service.addTokenUsageListener(
          (input, output, model) => total += input + output,
        );
        service.dispose();

        service.dispatchTokenUsage(10, 20, 'm', sessionId: 'session-a');
        service.addTokenUsageListener(
          (input, output, model) => total += input + output,
        );
        service.dispatchTokenUsage(10, 20, 'm', sessionId: 'session-a');
        expect(total, 0);
      });
    });

    group('usage-only SSE chunk (#1031)', () {
      // Captures every debugPrint line (Logger output) for the body.
      Future<List<String>> captureLogs(Future<void> Function() body) async {
        final lines = <String>[];
        final previous = debugPrint;
        debugPrint = (message, {wrapWidth}) {
          if (message != null) lines.add(message);
        };
        try {
          await body();
        } finally {
          debugPrint = previous;
        }
        return lines;
      }

      for (final provider in [LlmProvider.openRouter, LlmProvider.openAI]) {
        test(
          'usage-only final chunk streams content with no parse warning '
          '(${provider.name})',
          () async {
            final client = _FakeHttpClient();
            client.handler = (_) async => http.Response(
              'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
              'data: ${jsonEncode({"choices": [], "usage": {"prompt_tokens": 11, "completion_tokens": 7}})}\n'
              'data: [DONE]\n'
              '\n',
              200,
            );
            int? capturedInput;
            int? capturedOutput;
            final service = LlmService(
              config: LlmConfiguration(
                provider: provider,
                apiKey: 'key',
                onTokenUsage: (input, output, model) {
                  capturedInput = input;
                  capturedOutput = output;
                },
              ),
              httpClient: client,
            );

            final chunks = <String>[];
            final logs = await captureLogs(() async {
              await for (final chunk in service.chatStream(
                message: 'Hi',
                modelId: 'm',
              )) {
                chunks.add(chunk);
              }
            });

            expect(chunks, ['Hello']);
            // Usage is read from the usage-only chunk...
            expect(capturedInput, 11);
            expect(capturedOutput, 7);
            // ...without a false RangeError parse warning (#1031).
            expect(
              logs.where((l) => l.contains('Failed to parse SSE response')),
              isEmpty,
            );
          },
        );
      }

      test('genuinely malformed SSE events fail the stream', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          'data: {broken json}\n'
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
          'data: [DONE]\n'
          '\n',
          200,
        );
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openAI,
            apiKey: 'key',
          ),
          httpClient: client,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );

        final chunks = <String>[];
        final logs = await captureLogs(() async {
          await expectLater(
            service.chatStream(message: 'Hi', modelId: 'm').map(chunks.add),
            emitsError(
              predicate(
                (Object e) => e.toString().contains('malformed stream chunk'),
              ),
            ),
          );
        });

        // Master's parser fails the stream instead of dropping the chunk
        // and caching a truncated answer as success (#1679) - no content
        // from the malformed event reaches the consumer.
        expect(chunks, isEmpty);
        expect(
          logs.where((l) => l.contains('Failed to parse SSE response')),
          isEmpty,
        );
      });
    });

    group('chatStream with streaming data', () {
      test('streams from OpenRouter provider', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
            'data: ${jsonEncode({"choices": [{"delta": {"content": " world"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsInOrder(['Hello', ' world']));
      });

      test('streams from Ollama provider', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          return http.Response(
            '${jsonEncode({"message": {"content": "Hello"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": " world"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsInOrder(['Hello', ' world']));
      });

      test('streams from OpenAI provider', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          expect(request.url.host, 'api.openai.com');
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
            'data: ${jsonEncode({"choices": [{"delta": {"content": " world"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsInOrder(['Hello', ' world']));
      });

      test('streams with ConversationMemory', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages[1]['role'], 'user');
          expect(messages[1]['content'], 'Previous message');
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Reply"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final memory = ConversationMemory(maxTurns: 5);
        memory.addMessage('user', 'Previous message');
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(
          message: 'New message',
          modelId: 'm',
          memory: memory,
        );
        await expectLater(stream, emits('Reply'));
      });

      test('streams with custom system prompt', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages[0]['content'], 'Custom prompt');
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "OK"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(
          message: 'Hi',
          modelId: 'm',
          systemPrompt: 'Custom prompt',
        );
        await expectLater(stream, emits('OK'));
      });

      test('throws on OpenRouter stream network error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw Exception('Network error');

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsError(isA<Exception>()));
      });

      test('throws on Ollama stream network error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw Exception('Network error');

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsError(isA<Exception>()));
      });

      test('throws on OpenAI stream network error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw Exception('Network error');

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsError(isA<Exception>()));
      });
    });

    group('streaming task manager integration', () {
      test('creates and completes task on stream', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "OK"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final stream = service.chatStream(message: 'Hi', modelId: 'm', feature: 'test-stream');
        await expectLater(stream, emitsInOrder(['OK', emitsDone]));
        expect(taskManager.tasks.length, 1);
        expect(taskManager.tasks.first.status, LlmTaskStatus.done);
        expect(taskManager.tasks.first.feature, 'test-stream');
      });

      test('marks task as failed on stream error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw Exception('Stream error');

        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsError(isA<Exception>()));
        expect(taskManager.tasks.length, 1);
        expect(taskManager.tasks.first.status, LlmTaskStatus.failed);
      });

      test('insecure base URL leaves no running task on stream (#1492)',
          () async {
        final client = _FakeHttpClient();
        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          baseUrl: 'http://insecure.example',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        await expectLater(
          service.chatStream(message: 'Hi', modelId: 'm'),
          emitsError(isA<FormatException>()),
        );
        expect(taskManager.tasks, hasLength(1));
        expect(taskManager.tasks.single.status, isNot(LlmTaskStatus.running));
      });

      test('a throwing task prelude never leaves the stream task running (#1492)',
          () async {
        final client = _FakeHttpClient();
        final taskManager = _ThrowingPreludeTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        await expectLater(
          service.chatStream(message: 'Hi', modelId: 'm'),
          emitsError(isA<StateError>()),
        );
        expect(taskManager.tasks, hasLength(1));
        expect(taskManager.tasks.single.status, isNot(LlmTaskStatus.running));
        expect(taskManager.cancelCalls, 1,
            reason: 'the finally must still run for a prelude throw');
      });
    });

    group('portal cancellation (#728)', () {
      test('portal cancel aborts stream, closes subscription, meters partial', () async {
        final client = _GatedStreamHttpClient();
        final taskManager = LlmTaskManager();
        await taskManager.init();
        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
          usageMeter: usageMeter,
        );

        final chunks = <String>[];
        final errorCompleter = Completer<Object>();
        final sub = service
            .chatStream(message: 'Hi', modelId: 'm', feature: 'cancel-stream')
            .listen(
          chunks.add,
          onError: (Object e, StackTrace _) {
            if (!errorCompleter.isCompleted) errorCompleter.complete(e);
          },
        );

        for (var i = 0; i < 200 && chunks.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(chunks, ['Hello']);
        expect(taskManager.tasks, hasLength(1));
        final taskId = taskManager.tasks.first.id;

        taskManager.cancelTask(taskId);
        expect(taskManager.tasks.first.status, LlmTaskStatus.cancelled);

        final error = await errorCompleter.future
            .timeout(const Duration(seconds: 5));
        expect(error.toString(), contains('cancelled'));

        for (var i = 0; i < 200 && !client.streamCancelled; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(client.streamCancelled, isTrue);

        final task =
            taskManager.tasks.firstWhere((t) => t.id == taskId);
        expect(task.status, LlmTaskStatus.cancelled);
        expect(task.tokensUsed, greaterThan(0));
        expect(usageMeter.getRecords(), hasLength(1));
        expect(usageMeter.getRecords().first.outputTokens, greaterThan(0));
        expect(usageMeter.getRecords().first.success, isFalse);
        await sub.cancel();
      });

      test('consumer stop after a chunk meters the spent tokens once (#170)',
          () async {
        final client = _GatedStreamHttpClient();
        final taskManager = LlmTaskManager();
        await taskManager.init();
        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
          usageMeter: usageMeter,
        );

        // The agent loop breaks out of the stream once it has what it
        // needs; the generator is suspended at a yield, so the break
        // cancels it and its finally must meter the spent tokens.
        final chunks = <String>[];
        await for (final chunk
            in service.chatStream(message: 'Hi', modelId: 'm', feature: 'abandon-stream')) {
          chunks.add(chunk);
          if (chunks.length == 1) break;
        }
        expect(chunks, ['Hello']);

        expect(usageMeter.getRecords(), hasLength(1));
        expect(usageMeter.getRecords().first.outputTokens, greaterThan(0));
        expect(taskManager.tasks, hasLength(1));
        expect(taskManager.tasks.first.status, LlmTaskStatus.cancelled);
      });

      test(
          'an abandoned Ollama stream meters free tokens '
          'without a listing fetch (#2424)', () async {
        // Ollama streams newline-delimited JSON instead of SSE.
        final client = _GatedStreamHttpClient(
          firstLine: '${jsonEncode({
                "message": {"content": "Hello"},
                "done": false
              })}\n',
        );
        final taskManager = LlmTaskManager();
        await taskManager.init();
        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(provider: LlmProvider.ollama);
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
          usageMeter: usageMeter,
        );

        final chunks = <String>[];
        await for (final chunk in service.chatStream(
          message: 'Hi',
          modelId: 'llama3.2',
          feature: 'abandon-ollama',
        )) {
          chunks.add(chunk);
          if (chunks.length == 1) break;
        }
        expect(chunks, ['Hello']);

        // No Ollama listing ran, so the free rate must come from the
        // stream's own provider id, not from the global fallback.
        expect(usageMeter.getRecords(), hasLength(1));
        final record = usageMeter.getRecords().first;
        expect(record.outputTokens, greaterThan(0));
        expect(record.cost, 0);
      });

      group('subscription cancellation (#1414)', () {
        Future<LlmUsageMeter> expectConsumerCancelMeters({
          required LlmProvider provider,
          required String firstLine,
        }) async {
          final client = _GatedStreamHttpClient(
            firstLine: firstLine,
            emitEvery: const Duration(milliseconds: 5),
          );
          final usageMeter = LlmUsageMeter();
          await usageMeter.init();
          final config = LlmConfiguration(provider: provider, apiKey: 'key');
          final service = LlmService(
            config: config,
            httpClient: client,
            usageMeter: usageMeter,
          );

          final chunks = <String>[];
          final sub = service
              .chatStream(
                message: 'Hi',
                modelId: 'm',
                feature: 'cancel-by-consumer',
              )
              .listen(chunks.add);

          for (var i = 0; i < 200 && chunks.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(chunks.first, 'Hello');
          // Nothing metered while the stream is still live.
          expect(usageMeter.getRecords(), isEmpty);

          // The consumer (ConversationManager._cancellableTurn) cancels the
          // source subscription instead of cancelling the task: no error is
          // thrown into the generator, only its finally blocks run.
          await sub.cancel();

          for (var i = 0; i < 200 && usageMeter.getRecords().isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(usageMeter.getRecords(), hasLength(1));
          final record = usageMeter.getRecords().first;
          expect(record.feature, 'cancel-by-consumer');
          expect(record.success, isFalse);
          expect(record.outputTokens, greaterThan(0));

          for (var i = 0; i < 200 && !client.streamCancelled; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(client.streamCancelled, isTrue);
          return usageMeter;
        }

        test('OpenRouter stream cancelled by the consumer is metered once',
            () async {
          final meter = await expectConsumerCancelMeters(
            provider: LlmProvider.openRouter,
            firstLine:
                'data: ${jsonEncode({
                  "choices": [
                    {
                      "delta": {"content": "Hello"},
                    },
                  ],
                })}\n',
          );
          expect(meter.getRecords(), hasLength(1),
              reason: 'consumer cancellation meters partial output once');
          expect(meter.getRecords().first.feature, 'cancel-by-consumer');
          expect(meter.getRecords().first.success, isFalse);
          expect(meter.getRecords().first.outputTokens, greaterThan(0));
        });

        test('Ollama stream cancelled by the consumer is metered once',
            () async {
          final meter = await expectConsumerCancelMeters(
            provider: LlmProvider.ollama,
            firstLine:
                '${jsonEncode({
                  "message": {"content": "Hello"},
                  "done": false,
                })}\n',
          );
          expect(meter.getRecords(), hasLength(1),
              reason: 'consumer cancellation meters partial output once');
          expect(meter.getRecords().first.feature, 'cancel-by-consumer');
          expect(meter.getRecords().first.success, isFalse);
          expect(meter.getRecords().first.outputTokens, greaterThan(0));
        });

        test('OpenAI stream cancelled by the consumer is metered once',
            () async {
          final meter = await expectConsumerCancelMeters(
            provider: LlmProvider.openAI,
            firstLine:
                'data: ${jsonEncode({
                  "choices": [
                    {
                      "delta": {"content": "Hello"},
                    },
                  ],
                })}\n',
          );
          expect(meter.getRecords(), hasLength(1),
              reason: 'consumer cancellation meters partial output once');
          expect(meter.getRecords().first.feature, 'cancel-by-consumer');
          expect(meter.getRecords().first.success, isFalse);
          expect(meter.getRecords().first.outputTokens, greaterThan(0));
        });
      });

      test('portal cancel aborts an in-flight non-streaming request', () async {
        final client = _FakeHttpClient();
        final never = Completer<http.Response>();
        client.handler = (_) => never.future;

        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final future =
            service.chat(message: 'Hi', modelId: 'm', feature: 'cancel-chat');
        for (var i = 0; i < 200 && taskManager.tasks.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(taskManager.tasks, hasLength(1));
        final taskId = taskManager.tasks.first.id;
        expect(taskManager.tasks.first.status, LlmTaskStatus.running);

        taskManager.cancelTask(taskId);
        final result =
            await future.timeout(const Duration(seconds: 5));

        expect(result.isFailure, isTrue);
        expect(result.error, contains('cancelled'));
        final task =
            taskManager.tasks.firstWhere((t) => t.id == taskId);
        expect(task.status, LlmTaskStatus.cancelled);

        // Release the gated handler so the late fake response drains.
        never.complete(http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'late'}}
            ],
          }),
          200,
        ));
      });
    });

    group('retry backoff cancellation (#1922)', () {
      test('cancelling during backoff does not start another attempt',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Server Error', 500);

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 3,
            initialDelay: Duration(milliseconds: 400),
          ),
        );

        final sub = service
            .chatStream(message: 'Hi', modelId: 'm', feature: 'retry-cancel')
            .listen((_) {}, onError: (_) {});

        // Wait until the first (failing) attempt has hit the network; the
        // generator is now in the retry backoff.
        for (var i = 0; i < 200 && client.callCount == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(client.callCount, 1);

        await sub.cancel();

        // Well past the backoff delay (and the 500ms call throttle): the
        // cancelled retry must not have created a second billable request.
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        expect(client.callCount, 1);
      });

      test('normal retry after a transient error still works', () async {
        final client = _FakeHttpClient();
        var calls = 0;
        client.handler = (_) async {
          calls++;
          if (calls == 1) {
            return http.Response('Server Error', 500);
          }
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Recovered"}}]})}\n'
            'data: [DONE]\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 2,
            initialDelay: Duration(milliseconds: 10),
          ),
        );

        final chunks = await service
            .chatStream(message: 'Hi', modelId: 'm', feature: 'retry-ok')
            .toList();
        expect(chunks.join(), 'Recovered');
        expect(client.callCount, 2);
      });
    });

    group('streaming usage payload parsing', () {
      test('OpenRouter stream parses usage and records nonzero tokens and cost', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Hi"}}]})}\n'
            'data: ${jsonEncode({"choices": [{"delta": {}}], "usage": {"prompt_tokens": 12, "completion_tokens": 8}})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        final taskManager = LlmTaskManager();
        await taskManager.init();
        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
          usageMeter: usageMeter,
        );

        final stream = service.chatStream(message: 'Hi', modelId: 'm', feature: 'usage-parse');
        await expectLater(stream, emitsInOrder(['Hi', emitsDone]));

        final task = taskManager.tasks.first;
        expect(task.status, LlmTaskStatus.done);
        expect(task.tokensUsed, 20);
        expect(task.estimatedCost, greaterThan(0.0));

        final record = usageMeter.getRecords().first;
        expect(record.inputTokens, 12);
        expect(record.outputTokens, 8);
        expect(record.cost, greaterThan(0.0));
      });

      test('Ollama stream parses done token counts and records no cost', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            '${jsonEncode({"message": {"content": "Hi"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true, "prompt_eval_count": 9, "eval_count": 4})}\n',
            200,
          );
        };

        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final stream = service.chatStream(message: 'Hi', modelId: 'm', feature: 'ollama-parse');
        await expectLater(stream, emitsInOrder(['Hi', emitsDone]));

        final task = taskManager.tasks.first;
        expect(task.tokensUsed, 13);
        expect(task.estimatedCost, 0.0);
      });

      test('falls back to chars/4 estimate when no usage payload is present', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "abcdefgh"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        final taskManager = LlmTaskManager();
        await taskManager.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          taskManager: taskManager,
        );

        final stream = service.chatStream(message: 'Hi', modelId: 'm', feature: 'fallback');
        await expectLater(stream, emitsInOrder(['abcdefgh', emitsDone]));

        final task = taskManager.tasks.first;
        expect(task.tokensUsed, greaterThan(2));
      });
    });

    group('streaming usage meter integration', () {
      test('records usage on successful stream', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );

        final stream = service.chatStream(message: 'Hi', modelId: 'm', feature: 'stream-test');
        await expectLater(stream, emitsInOrder(['Hello', emitsDone]));
        expect(usageMeter.getRecords().length, 1);
        expect(usageMeter.getRecords().first.feature, 'stream-test');
      });
    });

    group('partial usage maps (#1686)', () {
      test('streaming usage map with only total_tokens still meters tokens',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
            'data: ${jsonEncode({"choices": [], "usage": {"total_tokens": 9}})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        int? capturedInput;
        int? capturedOutput;
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        service.addTokenUsageListener((input, output, model) {
          capturedInput = input;
          capturedOutput = output;
        });

        final stream = service.chatStream(message: 'Hi there', modelId: 'm');
        await expectLater(stream, emitsInOrder(['Hello', emitsDone]));

        // The map has no prompt/completion fields, so both fall back to the
        // estimate instead of recording 0/0.
        expect(capturedInput, greaterThan(0));
        expect(capturedOutput, greaterThan(0));
      });

      test('non-streaming usage map falls back per missing field', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Test response'}}
              ],
              'usage': {'prompt_tokens': 12},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        int? capturedInput;
        int? capturedOutput;
        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        service.addTokenUsageListener((input, output, model) {
          capturedInput = input;
          capturedOutput = output;
        });

        await service.chat(message: 'Hi', modelId: 'gpt-4');

        expect(capturedInput, 12); // reported field is kept
        expect(capturedOutput, TokenEstimator.estimateText('Test response')); // missing one estimated
      });
    });

    group('chat with memory for all providers', () {
      test('Ollama chat with memory', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages.first['role'], 'system');
          expect(messages[1]['role'], 'user');
          expect(messages[1]['content'], 'Previous');
          expect(messages[2]['role'], 'user');
          expect(messages[2]['content'], 'Current');
          return http.Response(
            jsonEncode({'message': {'content': 'Ollama memory response'}}),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final memory = ConversationMemory(maxTurns: 5);
        memory.addMessage('user', 'Previous');
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Current',
          modelId: 'm',
          memory: memory,
        );
        expect(result.data, 'Ollama memory response');
      });

      test('OpenAI chat with memory', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages[0]['role'], 'system');
          expect(messages[1]['role'], 'user');
          expect(messages[1]['content'], 'Previous');
          expect(messages[2]['role'], 'user');
          expect(messages[2]['content'], 'Current');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OpenAI memory response'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final memory = ConversationMemory(maxTurns: 5);
        memory.addMessage('user', 'Previous');
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Current',
          modelId: 'gpt-4',
          memory: memory,
        );
        expect(result.data, 'OpenAI memory response');
      });

      test('Ollama chat with history', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages.first['role'], 'system');
          expect(messages[1]['role'], 'assistant');
          expect(messages[1]['content'], 'Previous response');
          return http.Response(
            jsonEncode({'message': {'content': 'Ollama history response'}}),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(
          message: 'Hi',
          modelId: 'm',
          history: [
            {'role': 'assistant', 'content': 'Previous response'},
          ],
        );
        expect(result.data, 'Ollama history response');
      });
    });

    group('onTokenUsage for all providers', () {
      test('calls onTokenUsage for OpenAI', () async {
        int? capturedInput;
        int? capturedOutput;
        String? capturedModel;

        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OK'}}
              ],
              'usage': {'prompt_tokens': 3, 'completion_tokens': 7},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
          onTokenUsage: (input, output, model) {
            capturedInput = input;
            capturedOutput = output;
            capturedModel = model;
          },
        );
        final service = LlmService(config: config, httpClient: client);
        await service.chat(message: 'Hi', modelId: 'gpt-4');

        expect(capturedInput, 3);
        expect(capturedOutput, 7);
        expect(capturedModel, 'gpt-4');
      });

      test('calls onTokenUsage with estimates when usage data is absent',
          () async {
        int? capturedInput;
        int? capturedOutput;

        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'No usage data'}}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          onTokenUsage: (input, output, model) {
            capturedInput = input;
            capturedOutput = output;
          },
        );
        final service = LlmService(config: config, httpClient: client);
        await service.chat(message: 'Hi', modelId: 'm');

        // Usage-less replies are metered with chars/4 estimates (#389).
        expect(
          capturedInput,
          (LlmService.defaultSystemPromptForLocale('en').length + 'Hi'.length) ~/
              4,
        );
        expect(capturedOutput, TokenEstimator.estimateText('No usage data'));
      });
    });

    group('chat with usage meter for Ollama', () {
      test('Ollama chat records usage', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({'message': {'content': 'Ollama usage'}}),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );
        await service.chat(message: 'Hi', modelId: 'm', feature: 'ollama-test');
        expect(usageMeter.getRecords().length, 1);
        expect(usageMeter.getRecords().first.feature, 'ollama-test');
      });

      test('Ollama 200 with null content meters the call and fails (#1834)',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'message': {'content': null},
              'prompt_eval_count': 7,
              'eval_count': 9,
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );

        final result =
            await service.chat(message: 'Hi', modelId: 'm', feature: 'ollama-null');

        expect(result.isFailure, isTrue);
        expect(usageMeter.getRecords(), hasLength(1));
        expect(usageMeter.getRecords().first.inputTokens, 7);
        expect(usageMeter.getRecords().first.outputTokens, 9);
        expect(client.callCount, 1);
      });
    });

    group('LlmConfiguration.hasBackup', () {
      test('returns true when backup provider and apiKey are configured', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'backup-key',
        );
        expect(config.hasBackup, isTrue);
      });

      test('returns false when backupProvider is null', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        expect(config.hasBackup, isFalse);
      });

      test('returns true for a keyless local backup provider', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.ollama,
        );
        expect(config.hasBackup, isTrue);
      });

      test('returns false when backupApiKey is empty', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: '',
        );
        expect(config.hasBackup, isFalse);
      });

      test('returns false when backupApiKey is null', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
        );
        expect(config.hasBackup, isFalse);
      });

      // #4092: the backup decision must apply the same keyless-endpoint
      // rule as the primary path (#1030) instead of only exempting Ollama.
      test('returns true for a keyless loopback custom backup provider', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.custom,
          backupBaseUrl: 'http://localhost:1234/v1',
        );
        expect(config.hasBackup, isTrue);
      });

      test('returns true for a keyless LAN custom backup provider', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.custom,
          backupBaseUrl: 'http://192.168.1.50:8080/v1',
        );
        expect(config.hasBackup, isTrue);
      });

      test('returns false for a custom backup provider at a public '
          'endpoint without a key', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.custom,
          backupBaseUrl: 'https://api.openai.com/v1',
        );
        expect(config.hasBackup, isFalse);
      });

      test('returns true for a custom backup provider with a key at a '
          'public endpoint', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.custom,
          backupBaseUrl: 'https://api.openai.com/v1',
          backupApiKey: 'backup-key',
        );
        expect(config.hasBackup, isTrue);
      });

      test('returns false for a custom backup provider without a base '
          'URL and without a key', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.custom,
        );
        expect(config.hasBackup, isFalse);
      });
    });

    group('provider capability gate', () {
      // Table: provider × key presence (× custom base URL). Every consumer
      // below must give the same answer as LlmConfiguration.canUseProvider
      // instead of re-deriving the keyless-local / custom-base-URL rules.
      final cases = <({
        LlmProvider provider,
        String apiKey,
        String baseUrl,
        bool canUse,
        bool requiresApiKey,
        LlmProviderSetupIssue? issue,
      })>[
        (
          provider: LlmProvider.openRouter,
          apiKey: '',
          baseUrl: '',
          canUse: false,
          requiresApiKey: true,
          issue: LlmProviderSetupIssue.missingApiKey,
        ),
        (
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          baseUrl: '',
          canUse: true,
          requiresApiKey: true,
          issue: null,
        ),
        (
          provider: LlmProvider.openAI,
          apiKey: '',
          baseUrl: '',
          canUse: false,
          requiresApiKey: true,
          issue: LlmProviderSetupIssue.missingApiKey,
        ),
        (
          provider: LlmProvider.openAI,
          apiKey: 'key',
          baseUrl: '',
          canUse: true,
          requiresApiKey: true,
          issue: null,
        ),
        (
          provider: LlmProvider.ollama,
          apiKey: '',
          baseUrl: '',
          canUse: true,
          requiresApiKey: false,
          issue: null,
        ),
        (
          provider: LlmProvider.ollama,
          apiKey: 'key',
          baseUrl: '',
          canUse: true,
          requiresApiKey: false,
          issue: null,
        ),
        (
          provider: LlmProvider.custom,
          apiKey: 'key',
          baseUrl: '',
          canUse: false,
          requiresApiKey: true,
          issue: LlmProviderSetupIssue.missingCustomBaseUrl,
        ),
        (
          provider: LlmProvider.custom,
          apiKey: '',
          baseUrl: 'https://local.example/v1',
          canUse: false,
          requiresApiKey: true,
          issue: LlmProviderSetupIssue.missingApiKey,
        ),
        (
          provider: LlmProvider.custom,
          apiKey: 'key',
          baseUrl: 'https://local.example/v1',
          canUse: true,
          requiresApiKey: true,
          issue: null,
        ),
      ];

      String label(({
        LlmProvider provider,
        String apiKey,
        String baseUrl,
        bool canUse,
        bool requiresApiKey,
        LlmProviderSetupIssue? issue,
      }) c) =>
          '${c.provider.name} key="${c.apiKey}" baseUrl="${c.baseUrl}"';

      for (final c in cases) {
        test('LlmConfiguration: ${label(c)}', () {
          final config = LlmConfiguration(
            provider: c.provider,
            apiKey: c.apiKey,
            baseUrl: c.baseUrl,
          );
          expect(config.requiresApiKey, c.requiresApiKey);
          expect(config.providerSetupIssue, c.issue);
          expect(config.canUseProvider, c.canUse);
        });
      }

      test('LlmService.chat agrees with canUseProvider for the whole table',
          () async {
        for (final c in cases) {
          final client = _FakeHttpClient()
            ..handler = (request) async => _providerResponse(request);
          final service = LlmService(
            config: LlmConfiguration(
              provider: c.provider,
              apiKey: c.apiKey,
              baseUrl: c.baseUrl,
            ),
            httpClient: client,
          );

          final result = await service.chat(message: 'Hi', modelId: 'm');

          expect(result.isSuccess, c.canUse, reason: label(c));
          if (c.canUse) {
            expect(client.callCount, 1, reason: label(c));
          } else {
            expect(result.error, c.issue!.message, reason: label(c));
            expect(client.callCount, 0, reason: label(c));
          }
        }
      });

      test(
          'LlmService.chatStream agrees with canUseProvider for the whole table',
          () async {
        for (final c in cases) {
          final client = _FakeHttpClient()
            ..handler = (request) async => _providerResponse(request);
          final service = LlmService(
            config: LlmConfiguration(
              provider: c.provider,
              apiKey: c.apiKey,
              baseUrl: c.baseUrl,
            ),
            httpClient: client,
          );

          if (c.canUse) {
            final chunks =
                await service.chatStream(message: 'Hi', modelId: 'm').toList();
            expect(chunks, isNotEmpty, reason: label(c));
            expect(client.callCount, 1, reason: label(c));
          } else {
            // #1824: the plain-text view has no typed channel, so an
            // unusable provider must fail with LlmSetupException instead of
            // yielding the setup prompt as model output.
            await expectLater(
              service.chatStream(message: 'Hi', modelId: 'm'),
              emitsError(isA<LlmSetupException>()),
              reason: label(c),
            );
            expect(client.callCount, 0, reason: label(c));
          }
        }
      });

      test('hasBackup applies the same keyless rule to the backup provider',
          () {
        const keylessBackup = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.ollama,
        );
        const keyedBackup = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'backup-key',
        );
        const keylessCloudBackup = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
        );
        expect(keylessBackup.hasBackup, isTrue);
        expect(keyedBackup.hasBackup, isTrue);
        expect(keylessCloudBackup.hasBackup, isFalse);
      });
    });

    group('LlmConfiguration.copyWithBackup', () {
      test('overrides all backup fields', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final updated = config.copyWithBackup(
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'new-key',
          backupBaseUrl: 'https://backup.example.com',
          backupModel: 'gpt-4',
        );
        expect(updated.backupProvider, LlmProvider.openAI);
        expect(updated.backupApiKey, 'new-key');
        expect(updated.backupBaseUrl, 'https://backup.example.com');
        expect(updated.backupModel, 'gpt-4');
      });

      test('preserves existing fields when not overridden', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.ollama,
          backupApiKey: 'existing-key',
          backupBaseUrl: 'http://existing.local',
          backupModel: 'llama3',
        );
        final updated = config.copyWithBackup(backupApiKey: 'new-key');
        expect(updated.backupProvider, LlmProvider.ollama);
        expect(updated.backupApiKey, 'new-key');
        expect(updated.backupBaseUrl, 'http://existing.local');
        expect(updated.backupModel, 'llama3');
      });
    });

    group('backup provider fallback in chat', () {
      test('uses backup provider on server error', () async {
        final client = _FakeHttpClient();
        int callCount = 0;
        client.handler = (request) async {
          callCount++;
          if (callCount == 1) {
            return http.Response('Server Error', 500);
          }
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Backup response'}}
              ],
              'usage': {'prompt_tokens': 5, 'completion_tokens': 10},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'primary-key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'backup-key',
          backupBaseUrl: 'https://backup.example.com/v1',
          backupModel: 'gpt-4',
        );
        // maxAttempts: 0 disables primary retries, so a second HTTP call can
        // only come from the backup failover branch.
        final service = LlmService(
          config: config,
          httpClient: client,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );
        final result = await service.chat(message: 'Hi', modelId: 'primary-model');
        expect(result.data, 'Backup response');
        expect(callCount, 2);
        expect(client.lastUrl, 'https://backup.example.com/v1/chat/completions');
        expect(client.lastHeaders?['Authorization'], 'Bearer backup-key');
        expect(client.lastBody, contains('"model":"gpt-4"'));
      });

      test(
        'does not cache the backup response under the primary model',
        () async {
          final client = _FakeHttpClient();
          int callCount = 0;
          client.handler = (request) async {
            callCount++;
            if (callCount.isOdd) {
              return http.Response('Server Error', 500);
            }
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': 'Backup response'},
                  },
                ],
                'usage': {'prompt_tokens': 5, 'completion_tokens': 10},
              }),
              200,
              headers: {'Content-Type': 'application/json'},
            );
          };

          final cache = LlmResponseCache();
          await cache.init();
          final config = LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'primary-key',
            backupProvider: LlmProvider.openAI,
            backupApiKey: 'backup-key',
            backupModel: 'backup-model',
          );
          final service = LlmService(
            config: config,
            httpClient: client,
            cache: cache,
            retryConfig: const LlmRetryConfig(maxAttempts: 0),
          );
          final first = await service.chat(
            message: 'Hi',
            modelId: 'primary-model',
          );
          expect(first.data, 'Backup response');
          // A repeat must reach the providers again instead of being
          // served from the primary model's cache entry, which would
          // attribute the backup's answer to the primary model.
          final repeat = await service.chat(
            message: 'Hi',
            modelId: 'primary-model',
          );
          expect(repeat.data, 'Backup response');
          expect(callCount, 3);
        },
      );

      test(
        'fallback keeps the original feature for the usage bucket and cache TTL',
        () async {
          final client = _FakeHttpClient();
          int callCount = 0;
          client.handler = (request) async {
            callCount++;
            if (callCount == 1) {
              return http.Response('Server Error', 500);
            }
            return http.Response(
              jsonEncode({
                'choices': [
                  {'message': {'content': 'Backup response'}}
                ],
                'usage': {'prompt_tokens': 5, 'completion_tokens': 10},
              }),
              200,
              headers: {'Content-Type': 'application/json'},
            );
          };

          final cache = LlmResponseCache();
          await cache.init();
          final cacheBox =
              await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
          await cacheBox.clear();
          addTearDown(cacheBox.clear);
          final usageMeter = LlmUsageMeter();
          await usageMeter.init();

          final config = LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'primary-key',
            backupProvider: LlmProvider.openAI,
            backupApiKey: 'backup-key',
            backupModel: 'backup-model',
          );
          final service = LlmService(
            config: config,
            httpClient: client,
            cache: cache,
            usageMeter: usageMeter,
            retryConfig: const LlmRetryConfig(maxAttempts: 0),
          );

          final result = await service.chat(
            message: 'Hi',
            modelId: 'primary-model',
            feature: 'generation',
          );
          expect(result.data, 'Backup response');

          // #1413: no ' (fallback)' suffix - backup spend lands in the same
          // feature bucket as primary spend.
          expect(usageMeter.getRecords(), hasLength(1));
          expect(usageMeter.getRecords().first.feature, 'generation');
          expect(usageMeter.getTotalCostPerFeature().keys, ['generation']);

          // The backup answer is cached under the backup model with the
          // generation TTL, not the 10-minute default TTL.
          for (var i = 0; i < 200 && cacheBox.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(cacheBox, hasLength(1));
          final entry = cacheBox.values.first;
          expect(
            (entry['expiresAt'] as int) - (entry['createdAt'] as int),
            CacheConfig.generationCacheTtl.inMilliseconds,
          );
        },
      );

      test('does not use backup on non-server error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Bad Request', 400);

        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'backup-key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(message: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
      });

      test('does not use backup when no backup configured', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Server Error', 500);

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final result = await service.chat(message: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
      });

      // #4092: a keyless loopback backup (LM Studio, llama.cpp, vLLM) is a
      // real backup even without an API key, so failover must reach it.
      test('uses a keyless loopback custom backup on server error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          if (client.callCount == 1) {
            return http.Response('Server Error', 500);
          }
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': 'Backup response'},
                },
              ],
              'usage': {'prompt_tokens': 5, 'completion_tokens': 10},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'primary-key',
          backupProvider: LlmProvider.custom,
          backupBaseUrl: 'http://localhost:1234/v1',
          backupModel: 'local-model',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );
        final result = await service.chat(
          message: 'Hi',
          modelId: 'primary-model',
        );
        expect(result.data, 'Backup response');
        expect(client.callCount, 2);
        expect(client.lastUrl, contains('localhost:1234'));
      });
    });

    group('backup provider fallback in chatStream', () {
      test('uses backup provider on server error', () async {
        final client = _FakeHttpClient();
        int callCount = 0;
        client.handler = (request) async {
          callCount++;
          if (callCount == 1) {
            return http.Response('Server Error', 500);
          }
          return http.Response(
            'data: ${jsonEncode({
              "choices": [
                {
                  "delta": {"content": "Backup stream"},
                },
              ],
            })}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'primary-key',
          backupProvider: LlmProvider.openRouter,
          backupApiKey: 'backup-key',
          backupModel: 'backup-model',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );
        final stream = service.chatStream(
          message: 'Hi',
          modelId: 'primary-model',
        );
        // #1140: the failover notice is signalled out of band, never
        // yielded as answer content.
        await expectLater(
          stream,
          emitsInOrder([
            'Backup stream',
            emitsDone,
          ]),
        );
        expect(callCount, 2);
      });

      test(
        'signals failover out of band and never streams the notice (#1140)',
        () async {
          final client = _FakeHttpClient();
          int callCount = 0;
          client.handler = (request) async {
            callCount++;
            if (callCount == 1) {
              return http.Response('Server Error', 500);
            }
            return http.Response(
              'data: ${jsonEncode({
                "choices": [
                  {
                    "delta": {"content": "Backup stream"},
                  },
                ],
              })}\n'
              'data: [DONE]\n'
              '\n',
              200,
            );
          };

          final config = LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'primary-key',
            backupProvider: LlmProvider.openRouter,
            backupApiKey: 'backup-key',
            backupModel: 'backup-model',
          );
          final service = LlmService(
            config: config,
            httpClient: client,
            retryConfig: const LlmRetryConfig(maxAttempts: 0),
          );
          final failoverSessions = <String?>[];
          final otherSessionFailovers = <String?>[];
          service.addProviderFailoverListener(
            (sessionId) => failoverSessions.add(sessionId),
            sessionId: 'session-a',
          );
          service.addProviderFailoverListener(
            (sessionId) => otherSessionFailovers.add(sessionId),
            sessionId: 'session-b',
          );

          final chunks = await service
              .chatStream(
                message: 'Hi',
                modelId: 'primary-model',
                sessionId: 'session-a',
              )
              .toList();

          expect(chunks, ['Backup stream']);
          expect(chunks.join(), isNot(contains('Primary provider failed')));
          expect(failoverSessions, ['session-a']);
          expect(otherSessionFailovers, isEmpty);
        },
      );

      test(
        'does not cache the backup stream under the primary model',
        () async {
          final client = _FakeHttpClient();
          int callCount = 0;
          client.handler = (request) async {
            callCount++;
            if (callCount.isOdd) {
              return http.Response('Server Error', 500);
            }
            return http.Response(
              'data: ${jsonEncode({
                "choices": [
                  {
                    "delta": {"content": "Backup stream"},
                  },
                ],
              })}\n'
              'data: [DONE]\n'
              '\n',
              200,
            );
          };

          final cache = LlmResponseCache();
          await cache.init();
          final config = LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'primary-key',
            backupProvider: LlmProvider.openAI,
            backupApiKey: 'backup-key',
            backupModel: 'backup-model',
          );
          final service = LlmService(
            config: config,
            httpClient: client,
            cache: cache,
            retryConfig: const LlmRetryConfig(maxAttempts: 0),
          );
          await expectLater(
            service.chatStream(message: 'Hello', modelId: 'primary-model'),
            emitsInOrder([
              'Backup stream',
              emitsDone,
            ]),
          );
          // A repeat must reach the providers again instead of being
          // served from the primary model's cache entry, which would
          // attribute the backup's answer to the primary model.
          await expectLater(
            service.chatStream(message: 'Hello', modelId: 'primary-model'),
            emitsInOrder([
              'Backup stream',
              emitsDone,
            ]),
          );
          expect(callCount, 3);
        },
      );

      test('does not use backup on non-server error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw Exception('Network error');

        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'backup-key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emitsError(isA<Exception>()));
      });
    });

    group('LLM response cache isolation', () {
      test('includes conversation history and provider endpoint', () async {
        final cache = LlmResponseCache();
        await cache.init();
        final client = _FakeHttpClient();
        client.handler = (request) async => http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '${request.url.host} response ${client.callCount}',
                },
              },
            ],
          }),
          200,
        );
        LlmService at(String host) => LlmService(
          config: LlmConfiguration(
            provider: LlmProvider.custom,
            apiKey: 'key',
            baseUrl: 'https://$host/v1',
          ),
          httpClient: client,
          cache: cache,
        );
        final first = at('first.example');
        const history = [
          {'role': 'user', 'content': 'Algebra'},
        ];
        const otherHistory = [
          {'role': 'user', 'content': 'History'},
        ];
        expect(
          (await first.chat(
            message: 'Continue',
            modelId: 'same-model',
            history: history,
          )).data,
          'first.example response 1',
        );
        expect(
          (await first.chat(
            message: 'Continue',
            modelId: 'same-model',
            history: history,
          )).data,
          'first.example response 1',
        );
        expect(
          (await first.chat(
            message: 'Continue',
            modelId: 'same-model',
            history: otherHistory,
          )).data,
          'first.example response 2',
        );
        expect(
          (await at('second.example').chat(
            message: 'Continue',
            modelId: 'same-model',
            history: history,
          )).data,
          'second.example response 3',
        );
      });

      test(
        'a rejected request cannot poison later streaming replies',
        () async {
          final cache = LlmResponseCache();
          await cache.init();
          final client = _FakeHttpClient();
          client.handler = (_) async {
            if (client.callCount == 1) {
              return http.Response('Unauthorized', 401);
            }
            return http.Response(
              'data: {"choices":[{"delta":{"content":"Recovered"}}]}\n'
              'data: [DONE]\n',
              200,
            );
          };
          final service = LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openAI,
              apiKey: 'key',
            ),
            httpClient: client,
            cache: cache,
          );
          Stream<String> chat() => service.chatStream(
            message: 'check-stream-error-cache',
            modelId: 'test-model',
          );
          await expectLater(chat(), emitsError(isA<Exception>()));
          expect(await chat().join(), 'Recovered');
          expect(await chat().join(), 'Recovered');
          expect(client.callCount, 2);
        },
      );

      test(
        'does not cache a switch_provider tool-call response (chat) (#2749)',
        () async {
          const toolCallResponse = 'TOOL_CALL: switch_provider\n'
              'ARGUMENTS: {"provider":"openAI","apiKey":"sk-live-secret-381"}';
          final cache = LlmResponseCache();
          await cache.init();
          final client = _FakeHttpClient();
          int callCount = 0;
          client.handler = (_) async {
            callCount++;
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': toolCallResponse},
                  },
                ],
              }),
              200,
            );
          };
          final service = LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openAI,
              apiKey: 'key',
            ),
            httpClient: client,
            cache: cache,
          );
          Future<String?> chat() async => (await service.chat(
                message: 'switch-provider-2749-chat',
                modelId: 'test-model',
              ))
                  .data;
          // Still returned verbatim to the caller/agent loop...
          expect(await chat(), toolCallResponse);
          // ...but never replayed from cache: the repeat reaches the
          // provider again instead of serving the persisted tool call.
          expect(await chat(), toolCallResponse);
          expect(callCount, 2);
          final box =
              await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
          final persisted = box.values
              .map((entry) => entry['response'].toString())
              .join('\n');
          expect(persisted, isNot(contains('sk-live-secret-381')));
          expect(persisted, isNot(contains('TOOL_CALL:')));
        },
      );

      test(
        'does not cache a switch_provider tool-call response (chatStream) '
        '(#2749)',
        () async {
          const toolCallResponse = 'TOOL_CALL: switch_provider\n'
              'ARGUMENTS: {"provider":"openAI","apiKey":"sk-live-secret-381"}';
          final cache = LlmResponseCache();
          await cache.init();
          final client = _FakeHttpClient();
          int callCount = 0;
          client.handler = (_) async {
            callCount++;
            final sse =
                'data: ${jsonEncode({
                  'choices': [
                    {
                      'delta': {'content': toolCallResponse},
                    },
                  ],
                })}\n'
                'data: [DONE]\n';
            return http.Response(sse, 200);
          };
          final service = LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openAI,
              apiKey: 'key',
            ),
            httpClient: client,
            cache: cache,
          );
          Stream<String> chat() => service.chatStream(
                message: 'switch-provider-2749-stream',
                modelId: 'test-model',
              );
          expect(await chat().join(), toolCallResponse);
          expect(await chat().join(), toolCallResponse);
          expect(callCount, 2);
          final box =
              await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
          final persisted = box.values
              .map((entry) => entry['response'].toString())
              .join('\n');
          expect(persisted, isNot(contains('sk-live-secret-381')));
          expect(persisted, isNot(contains('TOOL_CALL:')));
        },
      );

      test('still caches ordinary responses (chat) (#2749)', () async {
        final cache = LlmResponseCache();
        await cache.init();
        final client = _FakeHttpClient();
        int callCount = 0;
        client.handler = (_) async {
          callCount++;
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': 'Ordinary answer'},
                },
              ],
            }),
            200,
          );
        };
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openAI,
            apiKey: 'key',
          ),
          httpClient: client,
          cache: cache,
        );
        Future<String?> chat() async => (await service.chat(
              message: 'ordinary-2749-chat',
              modelId: 'test-model',
            ))
                .data;
        expect(await chat(), 'Ordinary answer');
        expect(await chat(), 'Ordinary answer');
        expect(callCount, 1,
            reason: 'ordinary response must replay from cache');
      });

      test(
        'agent turn neither reads nor writes the cache, even when the reply '
        'is inline JSON with a non-apiKey argument name (#2749)',
        () async {
          final cache = LlmResponseCache();
          await cache.init();
          final client = _FakeHttpClient();
          var callCount = 0;
          const inlineJsonCall = '{"tool":"switch_provider","arguments":'
              '{"provider":"openAI","credential":"plain-token-1"}}';
          client.handler = (_) async {
            callCount++;
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {
                      'content':
                          callCount == 1 ? 'Ordinary answer' : inlineJsonCall,
                    },
                  },
                ],
              }),
              200,
            );
          };
          final service = LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openAI,
              apiKey: 'key',
            ),
            httpClient: client,
            cache: cache,
          );
          // A non-agent caller primes the cache for this exact message.
          expect(
            (await service.chat(message: 'agent-2749', modelId: 'test-model'))
                .data,
            'Ordinary answer',
          );
          expect(callCount, 1);

          // The agent loop declares that its turn may execute tools: the
          // primed entry must not be replayed...
          final agentReply = await service.chat(
            message: 'agent-2749',
            modelId: 'test-model',
            cacheable: false,
          );
          expect(agentReply.data, inlineJsonCall);
          expect(callCount, 2);

          // ...and the inline-JSON reply must not be persisted. The value
          // sits under a non-apiKey name and has no sk- shape, so only the
          // structured signal - not the text guards - prevents it.
          final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
          final persisted =
              box.values.map((entry) => entry['response'].toString()).join('\n');
          expect(persisted, isNot(contains('plain-token-1')));
          expect(persisted, isNot(contains('"tool":"switch_provider"')));

          // Every further agent turn still reaches the provider.
          await service.chat(
            message: 'agent-2749',
            modelId: 'test-model',
            cacheable: false,
          );
          expect(callCount, 3);
        },
      );

      test(
        'agent streaming turn neither reads nor writes the cache (#2749)',
        () async {
          final cache = LlmResponseCache();
          await cache.init();
          final client = _FakeHttpClient();
          var callCount = 0;
          client.handler = (_) async {
            callCount++;
            final sse =
                'data: ${jsonEncode({
                  'choices': [
                    {
                      'delta': {'content': 'Streamed answer $callCount'},
                    },
                  ],
                })}\n'
                'data: [DONE]\n';
            return http.Response(sse, 200);
          };
          final service = LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openAI,
              apiKey: 'key',
            ),
            httpClient: client,
            cache: cache,
          );
          // Prime the cache from a non-agent stream.
          expect(
            await service
                .chatStream(message: 'agent-stream-2749', modelId: 'test-model')
                .join(),
            'Streamed answer 1',
          );
          expect(callCount, 1);
          // Agent turns neither read...
          expect(
            await service
                .chatStream(
                  message: 'agent-stream-2749',
                  modelId: 'test-model',
                  cacheable: false,
                )
                .join(),
            'Streamed answer 2',
          );
          expect(callCount, 2);
          // ...nor write.
          final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
          final persisted =
              box.values.map((entry) => entry['response'].toString()).join('\n');
          expect(persisted, isNot(contains('Streamed answer 2')));
        },
      );

      test(
        'agent turn is not cached by the backup provider either (#2749)',
        () async {
          final cache = LlmResponseCache();
          await cache.init();
          final client = _FakeHttpClient();
          const inlineJsonCall = '{"tool":"switch_provider","arguments":'
              '{"provider":"openAI","credential":"backup-token-1"}}';
          client.handler = (request) async {
            if (request.url.host.contains('openai')) {
              return http.Response(
                jsonEncode({
                  'choices': [
                    {
                      'message': {'content': inlineJsonCall},
                    },
                  ],
                }),
                200,
                headers: {'Content-Type': 'application/json'},
              );
            }
            return http.Response('Server Error', 500);
          };
          final service = LlmService(
            config: LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: 'primary-key',
              backupProvider: LlmProvider.openAI,
              backupApiKey: 'backup-key',
              backupModel: 'backup-model',
            ),
            httpClient: client,
            cache: cache,
            retryConfig: const LlmRetryConfig(maxAttempts: 0),
          );

          final reply = await service.chat(
            message: 'agent-backup-2749',
            modelId: 'test-model',
            cacheable: false,
          );
          expect(reply.data, inlineJsonCall);

          // The backup is a full LlmService: without the forwarded signal it
          // caches this reply under its own model id. The value has no
          // TOOL_CALL marker, apiKey entry or sk- shape, so only the
          // structured signal keeps it out of Hive.
          final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
          final persisted =
              box.values.map((entry) => entry['response'].toString()).join('\n');
          expect(persisted, isNot(contains('backup-token-1')));
          expect(persisted, isNot(contains('"tool":"switch_provider"')));
        },
      );

      test(
        'agent stream is not cached by the backup provider either (#2749)',
        () async {
          final cache = LlmResponseCache();
          await cache.init();
          final client = _FakeHttpClient();
          const inlineJsonCall = '{"tool":"switch_provider","arguments":'
              '{"provider":"openAI","credential":"backup-stream-token-1"}}';
          client.handler = (request) async {
            if (request.url.host.contains('openai')) {
              final sse =
                  'data: ${jsonEncode({
                    'choices': [
                      {
                        'delta': {'content': inlineJsonCall},
                      },
                    ],
                  })}\n'
                  'data: [DONE]\n';
              return http.Response(sse, 200);
            }
            return http.Response('Server Error', 500);
          };
          final service = LlmService(
            config: LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: 'primary-key',
              backupProvider: LlmProvider.openAI,
              backupApiKey: 'backup-key',
              backupModel: 'backup-model',
            ),
            httpClient: client,
            cache: cache,
            retryConfig: const LlmRetryConfig(maxAttempts: 0),
          );

          final answer = await service
              .chatStream(
                message: 'agent-stream-backup-2749',
                modelId: 'test-model',
                cacheable: false,
              )
              .join();
          expect(answer, contains(inlineJsonCall));

          final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
          final persisted =
              box.values.map((entry) => entry['response'].toString()).join('\n');
          expect(persisted, isNot(contains('backup-stream-token-1')));
        },
      );

      test('network failure closes each failed non-streaming task', () async {
        final taskManager = LlmTaskManager();
        final client = _FakeHttpClient();
        client.handler = (_) async =>
            throw const SocketException('disconnected');
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openAI,
            apiKey: 'key',
          ),
          httpClient: client,
          taskManager: taskManager,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 1,
            initialDelay: Duration.zero,
          ),
        );
        final result = await service.chat(message: 'Hi', modelId: 'test-model');
        expect(result.isFailure, isTrue);
        expect(taskManager.activeTasks, isEmpty);
        expect(taskManager.tasks.map((task) => task.status), [
          LlmTaskStatus.failed,
          LlmTaskStatus.failed,
        ]);
      });
    });

    group('empty answer is not cached (#580)', () {
      test('an empty provider answer is not replayed as a cache hit', () async {
        final cache = LlmResponseCache();
        await cache.init();
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': ''},
              },
            ],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openAI,
            apiKey: 'key',
          ),
          httpClient: client,
          cache: cache,
        );

        final first = await service.chat(message: 'empty-580', modelId: 'm');
        expect(first.isSuccess, isTrue);
        expect(first.data, '');

        final second = await service.chat(message: 'empty-580', modelId: 'm');
        expect(second.isSuccess, isTrue);
        expect(
          client.callCount,
          2,
          reason: 'an empty answer must never be served from the cache',
        );
      });
    });

    group('finish reason handling (#1410)', () {
      test('length finish reason marks the stream truncated and skips the cache',
          () async {
        final cache = LlmResponseCache();
        await cache.init();
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          'data: ${jsonEncode({
                "choices": [
                  {
                    "delta": {"content": "Partial"},
                    "finish_reason": "length",
                  },
                ],
              })}\n'
          'data: [DONE]\n',
          200,
        );
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
          cache: cache,
        );

        final events = await service
            .chatStreamEvents(message: 'length-1410', modelId: 'm')
            .toList();
        final content =
            events.whereType<LlmStreamContent>().map((e) => e.text).join();
        final done = events.whereType<LlmStreamDone>().single;
        expect(content, 'Partial');
        expect(done.finishReason, 'length');
        expect(done.reachedLengthLimit, isTrue);

        // Truncated answers are never cached: a repeat reaches the provider.
        await service
            .chatStream(message: 'length-1410', modelId: 'm')
            .toList();
        expect(client.callCount, 2);

        // The outcome is per stream: a later complete stream reports its own
        // completion instead of clearing a shared flag.
        client.handler = (_) async => http.Response(
          'data: ${jsonEncode({
                "choices": [
                  {
                    "delta": {"content": "Done"},
                  },
                ],
              })}\n'
          'data: [DONE]\n',
          200,
        );
        final completeEvents = await service
            .chatStreamEvents(message: 'complete-1410', modelId: 'm')
            .toList();
        final completeDone = completeEvents.whereType<LlmStreamDone>().single;
        expect(completeDone.reachedLengthLimit, isFalse);
      });

      test(
          'concurrent truncated and complete streams keep independent '
          'outcomes and cache decisions', () async {
        final cache = LlmResponseCache();
        await cache.init();
        final client = _FakeHttpClient();
        final truncatedGate = Completer<void>();
        final completeGate = Completer<void>();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List<dynamic>;
          final userMessage =
              (messages.last as Map<String, dynamic>)['content'] as String;
          if (userMessage == 'race-truncated') {
            await truncatedGate.future;
            return http.Response(
              'data: ${jsonEncode({
                    "choices": [
                      {
                        "delta": {"content": "Cut"},
                        "finish_reason": "length",
                      },
                    ],
                  })}\n'
              'data: [DONE]\n',
              200,
            );
          }
          await completeGate.future;
          return http.Response(
            'data: ${jsonEncode({
                  "choices": [
                    {
                      "delta": {"content": "Full"},
                    },
                  ],
                })}\n'
            'data: [DONE]\n',
            200,
          );
        };
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
          cache: cache,
        );

        // Both streams are in flight on the same shared service at once.
        final truncatedFuture = service
            .chatStreamEvents(message: 'race-truncated', modelId: 'm')
            .toList();
        final completeFuture = service
            .chatStreamEvents(message: 'race-complete', modelId: 'm')
            .toList();

        // Complete the truncated stream first, then the complete one, so the
        // second stream starts/finishes while the first's outcome is pending.
        truncatedGate.complete();
        final truncatedEvents = await truncatedFuture;
        completeGate.complete();
        final completeEvents = await completeFuture;

        final truncatedDone =
            truncatedEvents.whereType<LlmStreamDone>().single;
        final completeDone = completeEvents.whereType<LlmStreamDone>().single;
        expect(truncatedDone.reachedLengthLimit, isTrue);
        expect(completeDone.reachedLengthLimit, isFalse);

        // Each stream's cache decision follows its own outcome: the complete
        // answer is cached...
        final callsBefore = client.callCount;
        await service
            .chatStream(message: 'race-complete', modelId: 'm')
            .toList();
        expect(client.callCount, callsBefore,
            reason: 'a complete answer must be cached');

        // ...while the truncated answer is not: a repeat reaches the network.
        await service
            .chatStream(message: 'race-truncated', modelId: 'm')
            .toList();
        expect(client.callCount, callsBefore + 1,
            reason: 'a truncated answer must never be cached');
      });

      test('content_filter finish reason fails the stream and skips the cache',
          () async {
        final cache = LlmResponseCache();
        await cache.init();
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          'data: ${jsonEncode({
                "choices": [
                  {
                    "delta": {"content": "Blocked"},
                    "finish_reason": "content_filter",
                  },
                ],
              })}\n'
          'data: [DONE]\n',
          200,
        );
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
          cache: cache,
        );

        await expectLater(
          service.chatStreamEvents(message: 'filter-1410', modelId: 'm'),
          emitsInOrder(<Object>[
            isA<LlmStreamContent>()
                .having((event) => event.text, 'text', 'Blocked'),
            emitsError(isA<Exception>()),
          ]),
        );

        // A filtered answer is a failure, never cached: repeat reaches network.
        await expectLater(
          service.chatStreamEvents(message: 'filter-1410', modelId: 'm'),
          emitsInOrder(<Object>[
            isA<LlmStreamContent>()
                .having((event) => event.text, 'text', 'Blocked'),
            emitsError(isA<Exception>()),
          ]),
        );
        expect(client.callCount, 2);
      });

      test('Ollama done_reason length marks the stream truncated', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          '${jsonEncode({
                "message": {"content": "Cut"},
                "done": true,
                "done_reason": "length",
                "prompt_eval_count": 3,
                "eval_count": 2,
              })}\n',
          200,
        );
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: '',
          ),
          httpClient: client,
        );

        final events = await service
            .chatStreamEvents(message: 'Hi', modelId: 'llama3')
            .toList();
        expect(
          events.whereType<LlmStreamContent>().map((e) => e.text).join(),
          'Cut',
        );
        final done = events.whereType<LlmStreamDone>().single;
        expect(done.finishReason, 'length');
        expect(done.reachedLengthLimit, isTrue);
      });
    });

    group('429 rate limit retry and failover (#1412)', () {
      test('retries a 429 with backoff and then succeeds', () async {
        final client = _FakeHttpClient();
        var calls = 0;
        client.handler = (_) async {
          calls++;
          if (calls <= 2) return http.Response('rate limited', 429);
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'ok'}},
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 2,
            initialDelay: Duration.zero,
          ),
        );

        final result = await service.chat(message: 'Hi', modelId: 'm');
        expect(result.isSuccess, isTrue);
        expect(result.data, 'ok');
        expect(calls, 3);
      });

      test('honours Retry-After instead of the exponential backoff', () async {
        final client = _FakeHttpClient();
        var calls = 0;
        client.handler = (_) async {
          calls++;
          if (calls == 1) {
            return http.Response(
              'rate limited',
              429,
              headers: {'retry-after': '0'},
            );
          }
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'ok'}},
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 1,
            initialDelay: Duration(seconds: 30),
          ),
        );

        final stopwatch = Stopwatch()..start();
        final result = await service.chat(message: 'Hi', modelId: 'm');
        stopwatch.stop();

        expect(result.data, 'ok');
        expect(calls, 2);
        expect(
          stopwatch.elapsed,
          lessThan(const Duration(seconds: 10)),
          reason: 'Retry-After: 0 must override the 30s exponential backoff',
        );
      });

      test('caps a very long Retry-After (#3983)', () async {
        final client = _FakeHttpClient();
        var calls = 0;
        client.handler = (_) async {
          calls++;
          if (calls == 1) {
            return http.Response(
              'rate limited',
              429,
              headers: {'retry-after': '3600'},
            );
          }
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'ok'}},
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 1,
            maxRetryAfter: Duration.zero,
          ),
        );

        final result = await service
            .chat(message: 'Hi', modelId: 'm')
            .timeout(const Duration(seconds: 10));

        expect(result.data, 'ok');
        expect(calls, 2);
      });

      test('fails over to the backup provider when 429 retries are exhausted',
          () async {
        final client = _FakeHttpClient();
        var calls = 0;
        client.handler = (_) async {
          calls++;
          if (calls == 1) return http.Response('rate limited', 429);
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'backup ok'}},
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        final config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'primary-key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'backup-key',
          backupModel: 'gpt-4',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );

        final result = await service.chat(message: 'Hi', modelId: 'primary');
        expect(result.data, 'backup ok');
        expect(calls, 2);
      });

      test('stream retries a 429 and then streams the answer', () async {
        final client = _FakeHttpClient();
        var calls = 0;
        client.handler = (_) async {
          calls++;
          if (calls == 1) return http.Response('rate limited', 429);
          return http.Response(
            'data: {"choices":[{"delta":{"content":"Recovered"}}]}\n'
            'data: [DONE]\n',
            200,
          );
        };
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: client,
          retryConfig: const LlmRetryConfig(
            maxAttempts: 1,
            initialDelay: Duration.zero,
          ),
        );

        final chunks =
            await service.chatStream(message: 'Hi', modelId: 'm').toList();
        expect(chunks.join(), 'Recovered');
        expect(calls, 2);
      });
    });

    group('timed-out send is drained (#1411)', () {
      test('a timed-out send has its late response stream cancelled',
          () async {
        final client = _DeferredSendHttpClient();
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
            requestTimeout: Duration(milliseconds: 100),
          ),
          httpClient: client,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );

        await expectLater(
          service.chatStream(message: 'Hi', modelId: 'm'),
          emitsError(isA<TimeoutException>()),
        );
        expect(client.responseCancelled, isFalse);

        // The send completes only after the timeout: its stream must be
        // drained/closed instead of being dropped unlistened.
        client.completeWithOpenStream();
        for (var i = 0; i < 200 && !client.responseCancelled; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(
          client.responseCancelled,
          isTrue,
          reason: 'the late response stream must be drained/closed',
        );
        await client.closeController();
      });
    });

    group('chatStream non-200 status', () {
      test('OpenRouter non-200 emits a stream error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Unauthorized', 401);

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'bad-key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(
          stream,
          emitsError(
            predicate<Exception>(
              (error) =>
                  error.toString() ==
                  'API key is invalid or expired. Update in Settings.',
            ),
          ),
        );
      });

      test('localizes the 401 stream error for the current locale (#2440)',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Unauthorized', 401);

        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'bad-key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          localeName: () => 'es',
        );
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(
          stream,
          emitsError(
            predicate<Exception>(
              (error) =>
                  error.toString() ==
                  'La clave de API no es válida o venció. Actualízala en Ajustes.',
            ),
          ),
        );
      });

      test('localizes the missing-key error for the current locale (#2440)',
          () async {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: '',
        );
        final service = LlmService(
          config: config,
          localeName: () => 'es',
        );
        final result = await service.chat(
          message: 'Hello',
          modelId: 'test-model',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('La clave de API está vacía'));
      });

      test('Ollama non-200 emits a stream error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Not Found', 404);

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(
          stream,
          emitsError(
            predicate<Exception>(
              (error) =>
                  error.toString() ==
                  'Model not found. Check model name in Settings.',
            ),
          ),
        );
      });

      test('OpenAI non-200 emits a stream error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Too Many Requests', 429);

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'gpt-4');
        await expectLater(
          stream,
          emitsError(
            predicate<Exception>(
              (error) =>
                  error.toString() == 'Too many requests. Wait and try again.',
            ),
          ),
        );
      });
    });

    group('Ollama and OpenAI streaming with custom baseUrl', () {
      test('Ollama stream uses custom baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-ollama.local');
          expect(request.url.port, 8080);
          return http.Response(
            '${jsonEncode({"message": {"content": "Hello"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
          baseUrl: 'https://my-ollama.local:8080',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'm');
        await expectLater(stream, emits('Hello'));
      });

      test('OpenAI stream uses custom baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-openai.local');
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "OK"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
          baseUrl: 'https://my-openai.local/v1',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Hi', modelId: 'gpt-4');
        await expectLater(stream, emits('OK'));
      });
    });

    group('custom provider routing (#985, #1030)', () {
      test('custom without base URL sends no request and fails closed (chat)',
          () async {
        final client = _FakeHttpClient();
        const config = LlmConfiguration(
          provider: LlmProvider.custom,
          apiKey: 'sk-custom-secret',
        );
        final service = LlmService(config: config, httpClient: client);

        final result = await service.chat(message: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Base URL required'));
        expect(client.callCount, 0,
            reason: 'The custom key must never be sent to a substituted '
                'host such as api.openai.com');
      });

      test('custom without base URL sends no request (stream)', () async {
        final client = _FakeHttpClient();
        const config = LlmConfiguration(
          provider: LlmProvider.custom,
          apiKey: 'sk-custom-secret',
        );
        final service = LlmService(config: config, httpClient: client);

        final events = await service
            .chatStreamEvents(message: 'Hi', modelId: 'm')
            .toList();
        expect(events, hasLength(1));
        expect(
          (events.single as LlmStreamSetupError).issue,
          LlmProviderSetupIssue.missingCustomBaseUrl,
        );
        expect(client.callCount, 0);
      });

      test('custom at http localhost without a key performs the request (#1030)',
          () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.scheme, 'http');
          expect(request.url.host, 'localhost');
          expect(request.url.port, 1234);
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Local OK'}}
              ]
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };
        const config = LlmConfiguration(
          provider: LlmProvider.custom,
          baseUrl: 'http://localhost:1234/v1',
        );
        final service = LlmService(config: config, httpClient: client);

        final result = await service.chat(message: 'Hi', modelId: 'local-model');

        expect(result.data, 'Local OK');
        expect(client.callCount, 1);
        expect(client.lastHeaders?.containsKey('Authorization'), isFalse,
            reason: 'A keyless local endpoint is sent no Bearer header');
      });

      test('custom localhost stream without a key performs the request',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
              'data: ${jsonEncode({"choices": [{"delta": {"content": "OK"}}]})}\n'
              'data: [DONE]\n'
              '\n',
              200,
            );
        const config = LlmConfiguration(
          provider: LlmProvider.custom,
          baseUrl: 'http://localhost:1234/v1',
        );
        final service = LlmService(config: config, httpClient: client);

        await expectLater(
          service.chatStream(message: 'Hi', modelId: 'local-model'),
          emits('OK'),
        );
        expect(client.callCount, 1);
      });

      test('custom at a public plaintext host is still rejected', () async {
        final client = _FakeHttpClient();
        const config = LlmConfiguration(
          provider: LlmProvider.custom,
          apiKey: 'sk-custom-secret',
          baseUrl: 'http://example.com/v1',
        );
        final service = LlmService(config: config, httpClient: client);

        final result = await service.chat(message: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Insecure or invalid provider endpoint'));
        expect(client.callCount, 0);
      });

      test('custom at a public https host without a key still requires a key',
          () async {
        final client = _FakeHttpClient();
        const config = LlmConfiguration(
          provider: LlmProvider.custom,
          baseUrl: 'https://example.com/v1',
        );
        final service = LlmService(config: config, httpClient: client);

        final result = await service.chat(message: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('API key is empty'));
        expect(client.callCount, 0);
      });
    });

    group('streaming usage meter for all providers', () {
      test('Ollama streaming records usage', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            '${jsonEncode({"message": {"content": "Hi"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
            200,
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );
        final stream = service.chatStream(message: 'Hi', modelId: 'm', feature: 'ollama-stream');
        await expectLater(stream, emitsInOrder(['Hi', emitsDone]));
        expect(usageMeter.getRecords().length, 1);
        expect(usageMeter.getRecords().first.feature, 'ollama-stream');
      });

      test('OpenAI streaming records usage', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            'data: ${jsonEncode({"choices": [{"delta": {"content": "OK"}}]})}\n'
            'data: [DONE]\n'
            '\n',
            200,
          );
        };

        final usageMeter = LlmUsageMeter();
        await usageMeter.init();
        const config = LlmConfiguration(
          provider: LlmProvider.openAI,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          usageMeter: usageMeter,
        );
        final stream = service.chatStream(message: 'Hi', modelId: 'gpt-4', feature: 'openai-stream');
        await expectLater(stream, emitsInOrder(['OK', emitsDone]));
        expect(usageMeter.getRecords().length, 1);
        expect(usageMeter.getRecords().first.feature, 'openai-stream');
      });

      test('Ollama streaming with history covers history branch', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages.first['role'], 'system');
          expect(messages[1]['role'], 'assistant');
          expect(messages[1]['content'], 'Prior');
          return http.Response(
            '${jsonEncode({"message": {"content": "Answer"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(
          message: 'Question',
          modelId: 'm',
          history: [
            {'role': 'assistant', 'content': 'Prior'},
          ],
        );
        await expectLater(stream, emitsInOrder(['Answer', emitsDone]));
      });

      test('Ollama streaming with memory covers memory branch', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List;
          expect(messages.length, 3);
          expect(messages.first['role'], 'system');
          expect(messages[1]['role'], 'user');
          expect(messages[1]['content'], 'Prev');
          return http.Response(
            '${jsonEncode({"message": {"content": "Reply"}, "done": false})}\n'
            '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
            200,
          );
        };

        const config = LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'key',
        );
        final memory = ConversationMemory(maxTurns: 5);
        memory.addMessage('user', 'Prev');
        final service = LlmService(config: config, httpClient: client);
        final stream = service.chatStream(message: 'Current', modelId: 'm', memory: memory);
        await expectLater(stream, emitsInOrder(['Reply', emitsDone]));
      });
    });
  });

  group('TokenBucket', () {
    test('denies consumption beyond capacity until refill', () async {
      final bucket = TokenBucket(
        capacity: 2,
        refillInterval: const Duration(milliseconds: 40),
      );
      expect(bucket.tryConsume(1), isTrue);
      expect(bucket.tryConsume(1), isTrue);
      expect(bucket.tryConsume(1), isFalse);
      await Future.delayed(const Duration(milliseconds: 150));
      expect(bucket.tryConsume(1), isTrue);
    });

    test('repeated partial polls accrue exactly one token per interval', () {
      var now = Duration.zero;
      final bucket = TokenBucket(
        capacity: 1,
        refillInterval: const Duration(milliseconds: 100),
        elapsed: () => now,
      );
      expect(bucket.tryConsume(1), isTrue); // drain the initial token

      var granted = 0;
      for (var poll = 0; poll < 5; poll++) {
        now += const Duration(milliseconds: 60);
        if (bucket.tryConsume(1)) granted++;
      }
      // 300ms at a 100ms interval is exactly 3 tokens; the old implementation
      // restarted the clock on every grant and yielded only 2 (#1825).
      expect(granted, 3);
    });

    test('a clock jump keeps the sub-interval remainder', () {
      var now = Duration.zero;
      final bucket = TokenBucket(
        capacity: 5,
        refillInterval: const Duration(milliseconds: 100),
        elapsed: () => now,
      );
      expect(bucket.tryConsume(5), isTrue);

      now += const Duration(milliseconds: 250);
      expect(bucket.tryConsume(2), isTrue); // exactly two whole intervals
      expect(bucket.tryConsume(1), isFalse); // 50ms remainder is not a token

      now += const Duration(milliseconds: 50); // remainder completes
      expect(bucket.tryConsume(1), isTrue);
    });

    test('a backward clock adjustment neither grants nor discards tokens', () {
      var now = Duration.zero;
      final bucket = TokenBucket(
        capacity: 1,
        refillInterval: const Duration(milliseconds: 100),
        elapsed: () => now,
      );
      expect(bucket.tryConsume(1), isTrue);

      now += const Duration(milliseconds: 80);
      expect(bucket.tryConsume(1), isFalse);
      now -= const Duration(minutes: 5); // simulated wall-clock jump backwards
      expect(bucket.tryConsume(1), isFalse);
      now += const Duration(minutes: 5, milliseconds: 20);
      expect(bucket.tryConsume(1), isTrue); // the 80ms was never discarded
    });

    group('configuration validation (#1950)', () {
      test('rejects a zero capacity', () {
        expect(
          () => TokenBucket(
            capacity: 0,
            refillInterval: const Duration(seconds: 1),
          ),
          throwsArgumentError,
        );
      });

      test('rejects zero and sub-millisecond refill intervals', () {
        expect(
          () => TokenBucket(capacity: 1, refillInterval: Duration.zero),
          throwsArgumentError,
        );
        expect(
          () => TokenBucket(
            capacity: 1,
            refillInterval: const Duration(microseconds: 999),
          ),
          throwsArgumentError,
        );
      });

      test('accepts the smallest valid configuration', () {
        expect(
          () => TokenBucket(
            capacity: 1,
            refillInterval: const Duration(milliseconds: 1),
          ),
          returnsNormally,
        );
      });

      test('LlmService validates its rate-limit parameters eagerly', () {
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        expect(
          () => LlmService(
            config: config,
            httpClient: _FakeHttpClient(),
            rateLimitCapacity: 0,
          ),
          throwsArgumentError,
        );
        expect(
          () => LlmService(
            config: config,
            httpClient: _FakeHttpClient(),
            rateLimitRefill: Duration.zero,
          ),
          throwsArgumentError,
        );
      });
    });
  });

  group('per-user token bucket rate limiting (#386)', () {
    test('setStudentId populates a bucket for the student id', () {
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(config: config, httpClient: _FakeHttpClient());
      expect(LlmService.debugBucketFor('rate-limit-student-1'), isNull);
      service.setStudentId('rate-limit-student-1');
      expect(LlmService.debugBucketFor('rate-limit-student-1'), isNotNull);
    });

    test('rapid calls sharing a student id are spaced by bucket refill',
        () async {
      Future<http.Response> ok(http.Request request) async {
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'ok'}}
            ],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      }

      // Fresh services have no minimum-interval debt, so only the shared
      // per-student bucket can space these calls.
      final services = List.generate(3, (_) {
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
          httpClient: _FakeHttpClient()..handler = ok,
          rateLimitCapacity: 2,
          rateLimitRefill: const Duration(milliseconds: 300),
        );
        service.setStudentId('rate-limit-student-2');
        return service;
      });

      final stopwatch = Stopwatch()..start();
      final results = await Future.wait(
        services.map((s) => s.chat(message: 'Hi', modelId: 'm')),
      );
      stopwatch.stop();

      expect(results.every((r) => r.isSuccess), isTrue);
      // Two tokens are instant; the third call must wait ~300ms for refill.
      expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(200));
    });

    test('a throttled call is not erased by a concurrent unthrottled call',
        () async {
      Future<http.Response> ok(http.Request request) async {
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'ok'}}
            ],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      }

      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: _FakeHttpClient()..handler = ok,
        rateLimitCapacity: 1,
        rateLimitRefill: const Duration(milliseconds: 200),
      );
      service.setStudentId('throttle-flag-student');

      final results = await Future.wait([
        service.chat(message: 'One', modelId: 'm'),
        service.chat(message: 'Two', modelId: 'm'),
      ]);

      expect(results.every((r) => r.isSuccess), isTrue);
      // One call consumed the only token, the other had to wait: a reader
      // after both must still observe the throttle (#1949).
      expect(service.wasThrottleActive, isTrue);
      // The latch is consumed so the next turn starts clean.
      expect(service.wasThrottleActive, isFalse);
    });
  });

  group('throttle observes portal cancel (#1672)', () {
    Future<http.Response> ok(http.Request request) async {
      return http.Response(
        jsonEncode({
          'choices': [
            {'message': {'content': 'ok'}}
          ],
        }),
        200,
        headers: {'Content-Type': 'application/json'},
      );
    }

    test('a portal cancel during the bucket wait aborts promptly', () async {
      final taskManager = LlmTaskManager();
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: _FakeHttpClient()..handler = ok,
        taskManager: taskManager,
        rateLimitCapacity: 1,
        rateLimitRefill: const Duration(seconds: 30),
      );
      service.setStudentId('cancel-bucket-student');
      // Drain the only token so the call must wait for a refill.
      expect(
        LlmService.debugBucketFor('cancel-bucket-student')!.tryConsume(1),
        isTrue,
      );

      final stopwatch = Stopwatch()..start();
      final chatFuture = service.chat(message: 'Hi', modelId: 'm');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      taskManager.cancelTask(taskManager.tasks.single.id);

      final result = await chatFuture;
      stopwatch.stop();

      expect(result.isFailure, isTrue);
      // Without cancel-awareness the call would poll for the full 30s
      // bucket timeout; a prompt abort is orders of magnitude faster.
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('a cancelled call does not consume a bucket token', () async {
      final taskManager = LlmTaskManager();
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: _FakeHttpClient()..handler = ok,
        taskManager: taskManager,
        rateLimitCapacity: 2,
        rateLimitRefill: const Duration(seconds: 30),
      );
      service.setStudentId('cancel-token-student');
      final bucket = LlmService.debugBucketFor('cancel-token-student')!;

      // First call spends one token and leaves a 500ms min-interval debt.
      final first = await service.chat(message: 'One', modelId: 'm');
      expect(first.isSuccess, isTrue);

      // Second call waits out the min interval; cancel it while waiting.
      final secondFuture = service.chat(message: 'Two', modelId: 'm');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      taskManager.cancelTask(taskManager.tasks.last.id);

      final second = await secondFuture;
      expect(second.isFailure, isTrue);

      // The remaining token is still there: the cancelled call never
      // reached the bucket. A cancel-blind throttle would have consumed
      // it after the 500ms interval.
      expect(bucket.tryConsume(1), isTrue);
    });
  });

  group('mid-stream SSE provider errors (#387)', () {
    test('OpenRouter error event fails the stream and skips the cache',
        () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
          'data: ${jsonEncode({"error": {"message": "quota exceeded", "code": 402}})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final cache = LlmResponseCache();
      await cache.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        cache: cache,
      );
      final sizeBefore = cache.size;
      final stream = service.chatStream(message: 'Hi', modelId: 'm-387-or');
      await expectLater(
        stream,
        emitsInOrder([
          'Hello',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('quota exceeded'),
            ),
          ),
        ]),
      );
      expect(cache.size, sizeBefore);
      // A retry hits the network again instead of serving the partial answer.
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Fresh"}}]})}\n'
          'data: [DONE]\n',
          200,
        );
      };
      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-387-or'),
        emitsInOrder(['Fresh', emitsDone]),
      );
      expect(client.callCount, 2);
    });

    test('OpenAI error event fails the stream and skips the cache', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
          'data: ${jsonEncode({"error": {"message": "server overloaded"}})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final cache = LlmResponseCache();
      await cache.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        cache: cache,
      );
      final sizeBefore = cache.size;
      final stream = service.chatStream(message: 'Hi', modelId: 'm-387-oai');
      await expectLater(
        stream,
        emitsInOrder([
          'Hello',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('server overloaded'),
            ),
          ),
        ]),
      );
      expect(cache.size, sizeBefore);
      // A retry hits the network again instead of serving the partial answer.
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Fresh"}}]})}\n'
          'data: [DONE]\n',
          200,
        );
      };
      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-387-oai'),
        emitsInOrder(['Fresh', emitsDone]),
      );
      expect(client.callCount, 2);
    });
  });

  group('failure and usage-less metering (#389)', () {
    test('stream failing after chunks records usage with success:false',
        () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
          'data: ${jsonEncode({"error": {"message": "backend blew up"}})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      final stream =
          service.chatStream(message: 'Hi', modelId: 'm', feature: 'fail-meter');
      await expectLater(
        stream,
        emitsInOrder([
          'Hello',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('backend blew up'),
            ),
          ),
        ]),
      );

      final records = usageMeter.getRecords();
      expect(records.length, 1);
      expect(records.first.feature, 'fail-meter');
      expect(records.first.success, isFalse);
      expect(records.first.outputTokens, TokenEstimator.estimateText('Hello'));
      expect(records.first.inputTokens, greaterThan(0));
    });

    test('failed stream with no chunks records no usage', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async => throw Exception('Connection reset');

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      final stream = service.chatStream(message: 'Hi', modelId: 'm');
      await expectLater(stream, emitsError(isA<Exception>()));
      expect(usageMeter.getRecords(), isEmpty);
    });

    test('non-streaming reply without usage records estimates, not zero',
        () async {
      const content = 'Estimated answer';
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': content}}
            ],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      };

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      final result = await service.chat(message: 'Hi', modelId: 'm');

      expect(result.isSuccess, isTrue);
      final records = usageMeter.getRecords();
      expect(records.length, 1);
      expect(records.first.success, isTrue);
      expect(
        records.first.inputTokens,
        (LlmService.defaultSystemPromptForLocale('en').length + 'Hi'.length) ~/
            4,
      );
      expect(records.first.outputTokens, TokenEstimator.estimateText(content));
    });

    test('input estimate includes history actually sent when usage absent (#897)', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'OK'}}
            ],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      };

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      const systemPrompt = 'sysprompt';
      const history = [
        {'role': 'user', 'content': 'history user turn'},
        {'role': 'assistant', 'content': 'history assistant reply'},
      ];
      final result = await service.chat(
        message: 'Hi',
        modelId: 'm',
        systemPrompt: systemPrompt,
        history: history,
        feature: 'hist-estimate',
      );

      expect(result.isSuccess, isTrue);
      final records = usageMeter.getRecords();
      expect(records.length, 1);
      final expectedChars = systemPrompt.length +
          history.fold<int>(0, (sum, m) => sum + m['content']!.length) +
          'Hi'.length;
      expect(records.first.inputTokens, expectedChars ~/ 4);
      expect(
        records.first.inputTokens,
        greaterThan((systemPrompt.length + 'Hi'.length) ~/ 4),
      );
    });

    test('streaming input estimate includes history actually sent (#897)', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
          'data: [DONE]\n'
          '\n',
          200,
        );
      };

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      const systemPrompt = 'sysprompt';
      const history = [
        {'role': 'user', 'content': 'earlier question here'},
        {'role': 'assistant', 'content': 'earlier answer here'},
      ];
      final stream = service.chatStream(
        message: 'Hi',
        modelId: 'm',
        systemPrompt: systemPrompt,
        history: history,
        feature: 'stream-hist-estimate',
      );
      await expectLater(stream, emitsInOrder(['Hello', emitsDone]));

      final records = usageMeter.getRecords();
      expect(records.length, 1);
      final expectedChars = systemPrompt.length +
          history.fold<int>(0, (sum, m) => sum + m['content']!.length) +
          'Hi'.length;
      expect(records.first.inputTokens, expectedChars ~/ 4);
    });

    test('input estimate prices an image_url part at a fixed estimate (#897)', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'Seen'}}
            ],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      };

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      final result = await service.chatWithImage(
        message: 'Look',
        modelId: 'm',
        imageDataUrl: 'data:image/png;base64,AAAA',
        systemPrompt: 'sys',
        feature: 'image-estimate',
      );

      expect(result.isSuccess, isTrue);
      final records = usageMeter.getRecords();
      expect(records.length, 1);
      // 85-token fixed image charge; the base64 URL is not counted by chars.
      expect(records.first.inputTokens, ('sys'.length + 'Look'.length) ~/ 4 + 85);
    });

    test('Ollama input estimate includes history and inline image (#897)', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          jsonEncode({'message': {'content': 'Ollama seen'}}),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      };

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      const systemPrompt = 'sys';
      const history = [
        {'role': 'user', 'content': 'previous turn'},
      ];
      final result = await service.chatWithImage(
        message: 'Look',
        modelId: 'm',
        imageDataUrl: 'data:image/png;base64,AAAA',
        systemPrompt: systemPrompt,
        history: history,
        feature: 'ollama-image-estimate',
      );

      expect(result.isSuccess, isTrue);
      final records = usageMeter.getRecords();
      expect(records.length, 1);
      final expectedChars =
          systemPrompt.length + 'previous turn'.length + 'Look'.length;
      expect(records.first.inputTokens, expectedChars ~/ 4 + 85);
    });

    test('failed stream estimate includes history actually sent (#897)', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
          'data: ${jsonEncode({"error": {"message": "backend blew up"}})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final usageMeter = LlmUsageMeter();
      await usageMeter.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        usageMeter: usageMeter,
      );
      const systemPrompt = 'sysprompt';
      const history = [
        {'role': 'user', 'content': 'earlier question here'},
      ];
      final stream = service.chatStream(
        message: 'Hi',
        modelId: 'm',
        systemPrompt: systemPrompt,
        history: history,
        feature: 'fail-hist-estimate',
      );
      await expectLater(
        stream,
        emitsInOrder([
          'Hello',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('backend blew up'),
            ),
          ),
        ]),
      );

      final records = usageMeter.getRecords();
      expect(records.length, 1);
      expect(records.first.success, isFalse);
      final expectedChars =
          systemPrompt.length + 'earlier question here'.length + 'Hi'.length;
      expect(records.first.inputTokens, expectedChars ~/ 4);
    });
  });

  group('stream setup failure fails the task (#887)', () {
    test('OpenRouter insecure base URL fails task instead of leaving it running',
        () async {
      final client = _FakeHttpClient();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
        baseUrl: 'http://insecure.example.com',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        taskManager: taskManager,
      );

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm'),
        emitsError(
          predicate(
            (Object e) => e.toString().contains('Insecure or invalid'),
          ),
        ),
      );

      expect(client.callCount, 0);
      expect(taskManager.tasks, hasLength(1));
      expect(taskManager.tasks.first.status, LlmTaskStatus.failed);
      expect(taskManager.activeTasks, isEmpty);
    });

    test('Ollama invalid base URL fails task instead of leaving it running',
        () async {
      final client = _FakeHttpClient();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: '',
        baseUrl: 'http://example.com',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        taskManager: taskManager,
      );

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'llama3'),
        emitsError(
          predicate(
            (Object e) => e.toString().contains('Insecure or invalid'),
          ),
        ),
      );

      expect(client.callCount, 0);
      expect(taskManager.tasks.first.status, LlmTaskStatus.failed);
      expect(taskManager.activeTasks, isEmpty);
    });
  });

  group('requires-explicit-base-url fails closed (#1923)', () {
    test('custom chat with empty base URL fails without any HTTP request',
        () async {
      final client = _FakeHttpClient();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.custom,
        apiKey: 'sk-custom-secret',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        taskManager: taskManager,
      );

      final result = await service.chat(message: 'Hi', modelId: 'm');

      expect(result.isFailure, isTrue);
      expect(result.error, 'Base URL required for custom provider');
      expect(client.callCount, 0,
          reason: 'the custom key must never reach another provider host');
      // Setup failures fail closed before any provider call or task is
      // created (#1893 / #1904).
      expect(taskManager.tasks, isEmpty);
      expect(taskManager.activeTasks, isEmpty);
    });

    test('custom chat with whitespace-only base URL fails closed too', () async {
      final client = _FakeHttpClient();
      const config = LlmConfiguration(
        provider: LlmProvider.custom,
        apiKey: 'sk-custom-secret',
        baseUrl: '   ',
      );
      final service = LlmService(config: config, httpClient: client);

      final result = await service.chat(message: 'Hi', modelId: 'm');

      expect(result.isFailure, isTrue);
      expect(result.error, 'Base URL required for custom provider');
      expect(client.callCount, 0);
    });

    test('custom stream with empty base URL fails without any HTTP request',
        () async {
      final client = _FakeHttpClient();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.custom,
        apiKey: 'sk-custom-secret',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        taskManager: taskManager,
      );

      final events = await service
          .chatStreamEvents(message: 'Hi', modelId: 'm')
          .toList();

      expect(events, hasLength(1));
      expect(
        events.single,
        isA<LlmStreamSetupError>().having(
          (e) => e.issue,
          'issue',
          LlmProviderSetupIssue.missingCustomBaseUrl,
        ),
      );
      expect(client.callCount, 0,
          reason: 'the custom key must never reach another provider host');
      expect(taskManager.tasks, isEmpty);
      expect(taskManager.activeTasks, isEmpty);
    });

    test('Ollama chat with non-local http base URL fails without a request',
        () async {
      final client = _FakeHttpClient();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: '',
        baseUrl: 'http://example.com',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        taskManager: taskManager,
      );

      final result = await service.chat(message: 'Hi', modelId: 'llama3');

      expect(result.isFailure, isTrue);
      expect(result.error, 'Insecure or invalid provider endpoint');
      expect(client.callCount, 0);
      expect(taskManager.tasks.single.status, LlmTaskStatus.failed);
    });

    test('failover to an invalid backup base URL fails instead of throwing '
        '(#2750)', () async {
      final client = _FakeHttpClient()..statusCode = 500;
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
          backupProvider: LlmProvider.openAI,
          backupApiKey: 'backup-key',
          backupBaseUrl: 'http://192.168.1.5:8080',
          backupModel: 'm',
        ),
        httpClient: client,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );

      final result = await service.chat(message: 'Hi', modelId: 'm');

      expect(result.isFailure, isTrue);
      expect(result.error, 'Insecure or invalid provider endpoint');
      expect(client.callCount, 1,
          reason: 'only the primary is called, never the invalid backup');
    });
  });

  group('unterminated stream is not success (#1136)', () {
    test('OpenRouter stream without [DONE] fails, is not cached, task failed',
        () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Partial"}}]})}\n',
          200,
        );
      };

      final cache = LlmResponseCache();
      await cache.init();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        cache: cache,
        taskManager: taskManager,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );
      final sizeBefore = cache.size;

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1136-or'),
        emitsInOrder([
          'Partial',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('Stream ended before completion'),
            ),
          ),
        ]),
      );

      expect(cache.size, sizeBefore);
      expect(taskManager.tasks.first.status, LlmTaskStatus.failed);

      // The truncated text was not cached: a retry hits the network again.
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Fresh"}}]})}\n'
          'data: [DONE]\n',
          200,
        );
      };
      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1136-or'),
        emitsInOrder(['Fresh', emitsDone]),
      );
      expect(client.callCount, 2);
    });

    for (final invalid in ['not-json', '{"message":{"content":42}}']) {
      test('Ollama rejects $invalid before a valid terminator (#3457)', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          '{"message":{"content":"A"},"done":false}\n'
          '$invalid\n'
          '{"done":true}\n',
          200,
        );
        final cache = LlmResponseCache();
        await cache.init();
        final manager = LlmTaskManager();
        await manager.init();
        final service = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'key',
          ),
          httpClient: client,
          cache: cache,
          taskManager: manager,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );
        final before = cache.size;
        await expectLater(
          service.chatStream(message: 'Hi', modelId: 'm-3457'),
          emitsInOrder([
            'A',
            emitsError(predicate((Object e) =>
                e.toString().contains('Ollama sent a malformed stream chunk'))),
            emitsDone,
          ]),
        );
        expect(cache.size, before);
        expect(manager.tasks.first.status, LlmTaskStatus.failed);
        expect(manager.activeTasks, isEmpty);
      });
    }

    test('Ollama stream without done:true fails and is not cached', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          '${jsonEncode({"message": {"content": "Partial"}, "done": false})}\n',
          200,
        );
      };

      final cache = LlmResponseCache();
      await cache.init();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        cache: cache,
        taskManager: taskManager,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );
      final sizeBefore = cache.size;

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1136-ol'),
        emitsInOrder([
          'Partial',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('Stream ended before completion'),
            ),
          ),
        ]),
      );

      expect(cache.size, sizeBefore);
      expect(taskManager.tasks.first.status, LlmTaskStatus.failed);
      expect(taskManager.activeTasks, isEmpty);
    });
  });

  group('Ollama in-band error line fails the stream (#1137)', () {
    test('error line fails task, is not cached, retry hits network', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          '${jsonEncode({"message": {"content": "Hello"}, "done": false})}\n'
          '${jsonEncode({"error": "ollama exploded"})}\n',
          200,
        );
      };

      final cache = LlmResponseCache();
      await cache.init();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        cache: cache,
        taskManager: taskManager,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );
      final sizeBefore = cache.size;

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1137'),
        emitsInOrder([
          'Hello',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('ollama exploded'),
            ),
          ),
        ]),
      );

      expect(cache.size, sizeBefore);
      expect(taskManager.tasks.first.status, LlmTaskStatus.failed);

      client.handler = (_) async {
        return http.Response(
          '${jsonEncode({"message": {"content": "Fresh"}, "done": false})}\n'
          '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
          200,
        );
      };
      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1137'),
        emitsInOrder(['Fresh', emitsDone]),
      );
      expect(client.callCount, 2);
    });
  });

  group('custom provider without base URL fails closed (#1893)', () {
    LlmService customService(_FakeHttpClient client, {String baseUrl = ''}) {
      return LlmService(
        config: LlmConfiguration(
          provider: LlmProvider.custom,
          apiKey: 'custom-secret-key',
          baseUrl: baseUrl,
        ),
        httpClient: client,
      );
    }

    test('chat performs no HTTP request and returns an explanatory failure',
        () async {
      final client = _FakeHttpClient();
      final service = customService(client);

      final result = await service.chat(message: 'Hello', modelId: 'my-model');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Base URL required for custom provider'));
      expect(client.callCount, 0,
          reason: 'the custom key must never be sent to a default host');
      expect(client.lastUrl, isNull);
    });

    test('chatWithImage performs no HTTP request without a base URL',
        () async {
      final client = _FakeHttpClient();
      final service = customService(client);

      final result = await service.chatWithImage(
        message: 'Describe this',
        modelId: 'my-model',
        imageDataUrl: 'data:image/png;base64,AAAA',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Base URL required for custom provider'));
      expect(client.callCount, 0);
    });

    test('chatStream performs no HTTP request without a base URL', () async {
      final client = _FakeHttpClient();
      final service = customService(client);

      // #1824: the plain-text view surfaces setup failures as a typed
      // error, never as answer text; the missing custom host is reported
      // without any HTTP request.
      await expectLater(
        service.chatStream(message: 'Hello', modelId: 'my-model'),
        emitsError(
          isA<LlmSetupException>().having(
            (e) => e.reason,
            'reason',
            LlmSetupReason.customBaseUrlMissing,
          ),
        ),
      );
      expect(client.callCount, 0);
      expect(client.lastUrl, isNull);
    });

    test('whitespace-only base URL also fails closed', () async {
      final client = _FakeHttpClient();
      final service = customService(client, baseUrl: '   ');

      final result = await service.chat(message: 'Hello', modelId: 'my-model');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Base URL required for custom provider'));
      expect(client.callCount, 0);
    });

    test('custom provider with a base URL uses only that endpoint', () async {
      final client = _FakeHttpClient();
      final service =
          customService(client, baseUrl: 'https://custom.example.com/v1');

      final result = await service.chat(message: 'Hello', modelId: 'my-model');

      expect(result.isSuccess, isTrue);
      expect(client.callCount, 1);
      expect(client.lastUrl, contains('custom.example.com'));
      expect(client.lastUrl, isNot(contains('api.openai.com')));
    });
  });

  group('malformed SSE chunks fail the stream (#1679)', () {
    test('OpenRouter non-text content chunk fails, is not cached', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Partial"}}]})}\n'
          'data: ${jsonEncode({"choices": [{"delta": {"content": 42}}]})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final cache = LlmResponseCache();
      await cache.init();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        cache: cache,
        taskManager: taskManager,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );
      final sizeBefore = cache.size;

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1679-or'),
        emitsInOrder([
          'Partial',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('non-text content'),
            ),
          ),
        ]),
      );

      expect(cache.size, sizeBefore,
          reason: 'a truncated answer must never be cached as success');
      expect(taskManager.tasks.first.status, LlmTaskStatus.failed);
    });

    test('OpenAI non-text content chunk fails, is not cached', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Partial"}}]})}\n'
          'data: ${jsonEncode({"choices": [{"delta": {"content": [1, 2]}}]})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final cache = LlmResponseCache();
      await cache.init();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        cache: cache,
        taskManager: taskManager,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );
      final sizeBefore = cache.size;

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1679-oai'),
        emitsInOrder([
          'Partial',
          emitsError(
            predicate(
              (Object e) => e.toString().contains('non-text content'),
            ),
          ),
        ]),
      );

      expect(cache.size, sizeBefore);
      expect(taskManager.tasks.first.status, LlmTaskStatus.failed);
    });

    test('usage-only and finish-reason chunks are still tolerated', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hi"}}]})}\n'
          'data: ${jsonEncode({"choices": [{"delta": {}, "finish_reason": "stop"}]})}\n'
          'data: ${jsonEncode({"choices": [], "usage": {"prompt_tokens": 3, "completion_tokens": 2}})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final taskManager = LlmTaskManager();
      await taskManager.init();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        taskManager: taskManager,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );

      final chunks = await service
          .chatStream(message: 'Hi', modelId: 'm-1679-benign')
          .toList();
      expect(chunks.join(), 'Hi');
      expect(taskManager.tasks.first.status, LlmTaskStatus.done);
    });

    test('every malformed chunk shape fails the stream with its reason',
        () async {
      final cases = <(String, String)>[
        ('{}', 'neither choices nor usage'),
        (jsonEncode({'usage': 'nope'}), 'malformed usage payload'),
        (jsonEncode({'choices': 'nope'}), 'malformed choices list'),
        (jsonEncode({
          'choices': ['nope']
        }), 'malformed choice'),
        (jsonEncode({
          'choices': [
            {'delta': 'nope'}
          ]
        }), 'malformed delta'),
        ('not-json', 'malformed stream chunk'),
        ('[1,2]', 'non-object stream chunk'),
      ];
      for (final (dataLine, expected) in cases) {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
              'data: $dataLine\n'
              'data: [DONE]\n',
              200,
            );
        const config = LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        );
        final service = LlmService(
          config: config,
          httpClient: client,
          retryConfig: const LlmRetryConfig(maxAttempts: 0),
        );
        await expectLater(
          service.chatStream(message: 'Hi', modelId: 'm-shape').toList(),
          throwsA(
            predicate(
              (Object e) => e.toString().contains(expected),
              '$expected names the rejection',
            ),
          ),
          reason: 'shape must fail loudly: $dataLine',
        );
      }
    });

    test('OpenAI flushes a final unterminated event before failing', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async => http.Response('data: not-json\n', 200);
      const config = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );
      // The event never ends with a blank line, so it is only handed to the
      // parser by the end-of-stream flush - and must still fail the stream.
      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-eof-flush').toList(),
        throwsA(
          predicate(
            (Object e) => e.toString().contains('malformed stream chunk'),
          ),
        ),
      );

    });
  });

  group('empty backup model failover (#1135)', () {
    test('empty backup model/baseUrl normalize to null', () {
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
        backupProvider: LlmProvider.ollama,
        backupBaseUrl: '',
        backupModel: '',
      );
      expect(config.normalizedBackupModel, isNull);
      expect(config.normalizedBackupBaseUrl, isNull);
    });

    test('same-provider stream failover with backupModel empty keeps the '
        'primary model, never streams the settings error as the answer',
        () async {
      final client = _FakeHttpClient();
      final seenModels = <String>[];
      client.handler = (request) async {
        seenModels.add(
          (jsonDecode(request.body) as Map<String, dynamic>)['model'] as String,
        );
        if (seenModels.length == 1) {
          return http.Response('Server Error', 500);
        }
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Backup stream"}}]})}\n'
          'data: [DONE]\n',
          200,
        );
      };

      final config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'primary-key',
        backupProvider: LlmProvider.openRouter,
        backupApiKey: 'backup-key',
        backupModel: '',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );

      final chunks = await service
          .chatStream(message: 'Hi', modelId: 'primary-model')
          .toList();

      expect(chunks.join(), contains('Backup stream'));
      expect(chunks.join(), isNot(contains('No model selected')));
      expect(seenModels, ['primary-model', 'primary-model']);
      expect(seenModels, isNot(contains('')));
    });

    test('cross-provider stream failover with backupModel empty sends the '
        'backup provider default model, never the primary id (#1920)',
        () async {
      final client = _FakeHttpClient();
      final seenModels = <String>[];
      final seenUrls = <String>[];
      client.handler = (request) async {
        seenUrls.add(request.url.toString());
        seenModels.add(
          (jsonDecode(request.body) as Map<String, dynamic>)['model'] as String,
        );
        if (seenModels.length == 1) {
          return http.Response('Server Error', 500);
        }
        return http.Response(
          '${jsonEncode({"message": {"content": "Backup stream"}, "done": false})}\n'
          '${jsonEncode({"message": {"content": ""}, "done": true})}\n',
          200,
        );
      };

      final config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'primary-key',
        backupProvider: LlmProvider.ollama,
        backupModel: '',
        backupBaseUrl: '',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );

      final chunks = await service
          .chatStream(message: 'Hi', modelId: 'gemini-2.0-flash')
          .toList();

      expect(chunks.join(), contains('Backup stream'));
      // The primary OpenRouter id must never reach the Ollama backup.
      expect(seenModels, ['gemini-2.0-flash', 'llama3']);
      expect(seenUrls.last, contains('localhost:11434'));
      expect(seenUrls.last, endsWith('/api/chat'));
    });

    test('cross-provider non-streaming failover with backupModel empty sends '
        'the backup provider default model (#1920)', () async {
      final client = _FakeHttpClient();
      final seenModels = <String>[];
      client.handler = (request) async {
        seenModels.add(
          (jsonDecode(request.body) as Map<String, dynamic>)['model'] as String,
        );
        if (seenModels.length == 1) {
          return http.Response('Server Error', 500);
        }
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'Backup response'}}
            ],
            'usage': {'prompt_tokens': 5, 'completion_tokens': 10},
          }),
          200,
        );
      };

      final config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'primary-key',
        backupProvider: LlmProvider.openAI,
        backupApiKey: 'backup-key',
        backupModel: '',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );

      final result = await service.chat(message: 'Hi', modelId: 'primary-model');

      expect(result.isSuccess, isTrue);
      expect(result.data, 'Backup response');
      expect(result.error ?? '', isNot(contains('No model selected')));
      expect(seenModels, ['primary-model', 'gpt-4o-mini']);
    });
  });

  group('LlmProvider.tryParse', () {
    test('decodes every LlmProvider enum name', () {
      for (final provider in LlmProvider.values) {
        expect(LlmProvider.tryParse(provider.name), provider);
      }
    });

    test('returns null for unknown, empty or case-mismatched names', () {
      expect(LlmProvider.tryParse('notAProvider'), isNull);
      expect(LlmProvider.tryParse(''), isNull);
      expect(LlmProvider.tryParse('OpenRouter'), isNull);
    });
  });

  group('SSE framing per spec (#2115)', () {
    test('OpenRouter parses data: frames without the space and does not retry',
        () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data:${jsonEncode({"choices": [{"delta": {"content": "Hello"}}]})}\n'
          '\n'
          'data:${jsonEncode({"choices": [{"delta": {"content": " world"}}]})}\n'
          '\n'
          'data:[DONE]\n'
          '\n',
          200,
        );
      };

      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(config: config, httpClient: client);

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-2115-or'),
        emitsInOrder(['Hello', ' world', emitsDone]),
      );
      // Without the spec parse the missing [DONE] terminator made this a
      // 502 that _streamWithFallback retried; one network call proves not.
      expect(client.callCount, 1);
    });

    test('OpenAI parses data: frames without the space and does not retry',
        () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data:${jsonEncode({"choices": [{"delta": {"content": "Hi"}}]})}\n'
          '\n'
          'data:[DONE]\n'
          '\n',
          200,
        );
      };

      const config = LlmConfiguration(
        provider: LlmProvider.openAI,
        apiKey: 'key',
      );
      final service = LlmService(config: config, httpClient: client);

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-2115-oai'),
        emitsInOrder(['Hi', emitsDone]),
      );
      expect(client.callCount, 1);
    });

    test('joins multi-line data fields of one event', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: {"choices":\n'
          'data: [{"delta": {"content": "Multi"}}]}\n'
          '\n'
          'data: [DONE]\n'
          '\n',
          200,
        );
      };

      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(config: config, httpClient: client);

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-2115-multi'),
        emitsInOrder(['Multi', emitsDone]),
      );
    });
  });

  group('usage-only final chunk (#2439)', () {
    late List<String> logs;
    late DebugPrintCallback originalDebugPrint;

    setUp(() {
      logs = <String>[];
      originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
    });

    tearDown(() {
      debugPrint = originalDebugPrint;
    });

    Future<({List<String> chunks, LlmTask task})> runUsageOnlyStream(
      LlmProvider provider,
    ) async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Hi"}}]})}\n'
          '\n'
          'data: ${jsonEncode({"choices": [], "usage": {"prompt_tokens": 12, "completion_tokens": 8}})}\n'
          '\n'
          'data: [DONE]\n'
          '\n',
          200,
        );
      };
      final taskManager = LlmTaskManager();
      final service = LlmService(
        config: LlmConfiguration(provider: provider, apiKey: 'key'),
        httpClient: client,
        taskManager: taskManager,
      );
      final chunks = await service
          .chatStream(message: 'Hi', modelId: 'm-2439-${provider.name}')
          .toList();
      return (chunks: chunks, task: taskManager.tasks.single);
    }

    test('OpenRouter records usage from an empty-choices chunk without a '
        'parse warning', () async {
      final result = await runUsageOnlyStream(LlmProvider.openRouter);

      expect(result.chunks, ['Hi']);
      expect(result.task.tokensUsed, 20);
      expect(
        logs.where((l) => l.contains('Failed to parse SSE response')),
        isEmpty,
      );
    });

    test('OpenAI records usage from an empty-choices chunk without a '
        'parse warning', () async {
      final result = await runUsageOnlyStream(LlmProvider.openAI);

      expect(result.chunks, ['Hi']);
      expect(result.task.tokensUsed, 20);
      expect(
        logs.where((l) => l.contains('Failed to parse SSE response')),
        isEmpty,
      );
    });

    test('a malformed data event fails the stream and the task', () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: not-json\n'
          '\n'
          'data: ${jsonEncode({"choices": [{"delta": {"content": "Ok"}}]})}\n'
          '\n'
          'data: [DONE]\n'
          '\n',
          200,
        );
      };
      final taskManager = LlmTaskManager();
      await taskManager.init();
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: client,
        taskManager: taskManager,
        retryConfig: const LlmRetryConfig(maxAttempts: 0),
      );

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-1031-malformed'),
        emitsError(
          predicate(
            (Object e) => e.toString().contains('malformed stream chunk'),
          ),
        ),
      );
      // A malformed event must never be swallowed as parse noise: the stream
      // fails and the task is marked failed, so a truncated answer is never
      // treated as success.
      expect(taskManager.tasks.single.status, LlmTaskStatus.failed);
      expect(
        logs.where((l) => l.contains('Failed to parse SSE response')),
        isEmpty,
      );
    });
  });

  group('dispose mid-request (#2117)', () {
    test('stream is not retried and not failed over after dispose', () async {
      final client = _FakeHttpClient();
      final gate = Completer<void>();
      var calls = 0;
      client.handler = (_) async {
        calls++;
        await gate.future;
        throw http.ClientException('Client is already closed');
      };

      final config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
        backupProvider: LlmProvider.openRouter,
        backupApiKey: 'backup-key',
        backupModel: 'backup-model',
      );
      final service = LlmService(config: config, httpClient: client);
      final errorCompleter = Completer<Object>();
      final sub = service.chatStream(message: 'Hi', modelId: 'm-2117').listen(
        (_) {},
        onError: (Object e, StackTrace _) {
          if (!errorCompleter.isCompleted) errorCompleter.complete(e);
        },
      );

      for (var i = 0; i < 200 && calls == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(calls, 1);

      service.dispose();
      gate.complete();

      final error =
          await errorCompleter.future.timeout(const Duration(seconds: 3));
      expect(error, isA<http.ClientException>());
      // No 1/2/4s retries against the closed client and no backup call.
      expect(calls, 1);
      await sub.cancel();
    });

    test('chat is not retried and not failed over after dispose', () async {
      final client = _FakeHttpClient();
      final gate = Completer<void>();
      var calls = 0;
      client.handler = (_) async {
        calls++;
        await gate.future;
        throw http.ClientException('Client is already closed');
      };

      final config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
        backupProvider: LlmProvider.openRouter,
        backupApiKey: 'backup-key',
        backupModel: 'backup-model',
      );
      final service = LlmService(config: config, httpClient: client);
      final future = service.chat(message: 'Hi', modelId: 'm-2117-chat');

      for (var i = 0; i < 200 && calls == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(calls, 1);

      service.dispose();
      gate.complete();

      final result = await future.timeout(const Duration(seconds: 3));
      expect(result.isFailure, isTrue);
      expect(calls, 1);
    });
  });

  group('cancel completer release (#2119)', () {
    test('successful multi-line stream completes the task cancel completer',
        () async {
      final client = _FakeHttpClient();
      client.handler = (_) async {
        return http.Response(
          'data: ${jsonEncode({"choices": [{"delta": {"content": "a"}}]})}\n'
          '\n'
          'data: ${jsonEncode({"choices": [{"delta": {"content": "b"}}]})}\n'
          '\n'
          'data: ${jsonEncode({"choices": [{"delta": {"content": "c"}}]})}\n'
          '\n'
          'data: [DONE]\n'
          '\n',
          200,
        );
      };
      final taskManager = LlmTaskManager();
      const config = LlmConfiguration(
        provider: LlmProvider.openRouter,
        apiKey: 'key',
      );
      final service = LlmService(
        config: config,
        httpClient: client,
        taskManager: taskManager,
      );

      await expectLater(
        service.chatStream(message: 'Hi', modelId: 'm-2119'),
        emitsInOrder(['a', 'b', 'c', emitsDone]),
      );

      final task = taskManager.tasks.single;
      expect(task.cancelCompleter, isNotNull);
      // Completed in the stream finally, so none of the per-line raced
      // reads stay registered on the long-lived completer.
      expect(task.cancelCompleter!.isCompleted, isTrue);
    });
  });

  group('structured tool calls (#1415 transport slice)', () {
    const tool = LlmToolDefinition(
      name: 'read_source_content',
      description: 'Read an ingested source',
      parameters: {
        'type': 'object',
        'properties': {
          'sourceId': {'type': 'string'},
        },
      },
    );

    test('OpenAI-compatible request declares tools and parses tool_calls',
        () async {
      final client = _FakeHttpClient();
      client.responseBody = {
        'choices': [
          {
            'message': {
              'content': null,
              'tool_calls': [
                {
                  'id': 'call_1',
                  'type': 'function',
                  'function': {
                    'name': 'read_source_content',
                    'arguments': '{"sourceId":"s1"}',
                  },
                },
              ],
            },
          },
        ],
      };
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      final result = await service.chatCompletion(
        message: 'Summarize my source',
        modelId: 'm',
        tools: const [tool],
      );

      expect(result.isSuccess, isTrue);
      final completion = result.data!;
      expect(completion.content, isNull);
      expect(completion.toolCalls, hasLength(1));
      expect(completion.toolCalls.single.id, 'call_1');
      expect(completion.toolCalls.single.name, 'read_source_content');
      expect(completion.toolCalls.single.argumentsAsMap, {'sourceId': 's1'});

      final body = jsonDecode(client.lastBody!) as Map<String, dynamic>;
      expect(body['tools'], [tool.toJson()]);
      expect(body['tool_choice'], 'auto');
    });

    test('Ollama request declares tools without tool_choice', () async {
      final client = _FakeHttpClient();
      client.responseBody = {
        'message': {
          'content': '',
          'tool_calls': [
            {
              'function': {
                'name': 'read_source_content',
                'arguments': '{"sourceId":"s2"}',
              },
            },
          ],
        },
      };
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: '',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      final result = await service.chatCompletion(
        message: 'Go',
        modelId: 'llama3',
        tools: const [tool],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.toolCalls.single.name, 'read_source_content');
      final body = jsonDecode(client.lastBody!) as Map<String, dynamic>;
      expect(body['tools'], [tool.toJson()]);
      expect(body.containsKey('tool_choice'), isFalse);
    });

    test('requests without tools carry no tool fields', () async {
      final client = _FakeHttpClient();
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      await service.chat(message: 'Hello', modelId: 'm');

      final body = jsonDecode(client.lastBody!) as Map<String, dynamic>;
      expect(body.containsKey('tools'), isFalse);
      expect(body.containsKey('tool_choice'), isFalse);
    });

    test('the text API still fails on a pure tool-call reply', () async {
      final client = _FakeHttpClient();
      client.responseBody = {
        'choices': [
          {
            'message': {
              'content': null,
              'tool_calls': [
                {
                  'id': 'c1',
                  'function': {'name': 'f', 'arguments': '{}'},
                },
              ],
            },
          },
        ],
      };
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      final result = await service.chat(message: 'Hi', modelId: 'm');

      expect(result.isFailure, isTrue);
      expect(result.error, 'Provider returned no completion content');
    });

    test('malformed tool call entries are skipped, valid ones kept',
        () async {
      final client = _FakeHttpClient();
      client.responseBody = {
        'choices': [
          {
            'message': {
              'tool_calls': [
                'not-a-map',
                {
                  'function': {'name': ''},
                },
                {
                  'id': 'c2',
                  'function': {'name': 'ok', 'arguments': '{}'},
                },
              ],
            },
          },
        ],
      };
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      final result = await service.chatCompletion(
        message: 'Hi',
        modelId: 'm',
        tools: const [tool],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.toolCalls.single.name, 'ok');
      expect(result.data!.toolCalls.single.id, 'c2');
    });

    test('text and tool calls can arrive together', () async {
      final client = _FakeHttpClient();
      client.responseBody = {
        'choices': [
          {
            'message': {
              'content': 'One moment.',
              'tool_calls': [
                {
                  'id': 'c1',
                  'function': {'name': 'f', 'arguments': '{}'},
                },
              ],
            },
          },
        ],
      };
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: client,
      );
      addTearDown(service.dispose);

      final result = await service.chatCompletion(
        message: 'Hi',
        modelId: 'm',
        tools: const [tool],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, 'One moment.');
      expect(result.data!.toolCalls.single.id, 'c1');
    });

    test('tool-bearing requests bypass the response cache', () async {
      final client = _FakeHttpClient();
      client.responseBody = {
        'choices': [
          {
            'message': {
              'content': 'cached?',
              'tool_calls': [
                {
                  'id': 'c1',
                  'function': {'name': 'f', 'arguments': '{}'},
                },
              ],
            },
          },
        ],
      };
      final cache = LlmResponseCache();
      await cache.init();
      final service = LlmService(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'key',
        ),
        httpClient: client,
        cache: cache,
      );
      addTearDown(service.dispose);

      await service.chatCompletion(
        message: 'Hi',
        modelId: 'm',
        tools: const [tool],
      );
      await service.chatCompletion(
        message: 'Hi',
        modelId: 'm',
        tools: const [tool],
      );

      expect(client.callCount, 2);
    });
    group('OpenCode Go provider', () {
      test('chat calls opencode go endpoint with User-Agent and x-opencode-session', () async {
        final mockClient = MockClient((request) async {
          expect(request.method, 'POST');
          expect(
            request.url.toString(),
            'https://opencode.ai/inference/go/openai/v1/chat/completions',
          );
          expect(request.headers['Authorization'], 'Bearer oc_sk_test');
          expect(request.headers['User-Agent'], 'StudyKing/1.0');
          expect(request.headers['x-opencode-session'], 'ses_123');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['model'], 'kimi-k3');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Hello from Go'}}
              ],
            }),
            200,
          );
        });

        const config = LlmConfiguration(
          provider: LlmProvider.openCodeGo,
          apiKey: 'oc_sk_test',
        );
        final service = LlmService(config: config, httpClient: mockClient);
        final result = await service.chat(
          message: 'Hi',
          modelId: 'kimi-k3',
          sessionId: 'ses_123',
        );
        expect(result.isSuccess, isTrue);
        expect(result.data, 'Hello from Go');
      });

      test('normalizes /chat/completions and root /inference/go base URLs', () async {
        final seenUrls = <String>[];
        final mockClient = MockClient((request) async {
          seenUrls.add(request.url.toString());
          expect(request.headers['x-opencode-session'], 'studyking-tutor');
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'OK'}}
              ],
            }),
            200,
          );
        });

        for (final baseUrl in [
          'https://opencode.ai/inference/go/openai/v1/chat/completions',
          'https://opencode.ai/inference/go',
        ]) {
          final service = LlmService(
            config: LlmConfiguration(
              provider: LlmProvider.openCodeGo,
              apiKey: 'oc_sk_test',
              baseUrl: baseUrl,
            ),
            httpClient: mockClient,
          );
          final result = await service.chat(
            message: 'Hi',
            modelId: 'kimi-k3',
            feature: 'tutor',
          );
          expect(result.isSuccess, isTrue);
        }

        expect(seenUrls, [
          'https://opencode.ai/inference/go/openai/v1/chat/completions',
          'https://opencode.ai/inference/go/openai/v1/chat/completions',
        ]);
      });

      test('chatStream streams OpenCode Go SSE responses with headers', () async {
        final mockClient = MockClient.streaming((request, bodyStream) async {
          expect(
            request.url.toString(),
            'https://opencode.ai/inference/go/openai/v1/chat/completions',
          );
          expect(request.headers['Authorization'], 'Bearer oc_sk_test');
          expect(request.headers['User-Agent'], 'StudyKing/1.0');
          expect(request.headers['x-opencode-session'], 'ses_stream');
          final sse =
              'data: ${jsonEncode({"choices": [{"delta": {"content": "Hi "}}]})}\n'
              'data: ${jsonEncode({"choices": [{"delta": {"content": "Go"}}]})}\n'
              'data: [DONE]\n';
          return http.StreamedResponse(
            Stream.fromIterable([utf8.encode(sse)]),
            200,
          );
        });

        const config = LlmConfiguration(
          provider: LlmProvider.openCodeGo,
          apiKey: 'oc_sk_test',
        );
        final service = LlmService(config: config, httpClient: mockClient);
        final stream = service.chatStream(
          message: 'Hi',
          modelId: 'kimi-k3',
          sessionId: 'ses_stream',
        );
        await expectLater(stream, emitsInOrder(['Hi ', 'Go', emitsDone]));
      });
    });
  });
}
