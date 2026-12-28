import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';

class _FakeHttpClient extends http.BaseClient {
  Future<http.Response> Function(http.Request)? handler;
  int callCount = 0;
  final List<http.Request> requests = [];
  bool closed = false;

  @override
  void close() {
    closed = true;
    super.close();
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    callCount++;
    final req = request is http.Request
        ? request
        : http.Request(request.method, request.url)
          ..headers.addAll(request.headers);
    requests.add(req);
    final response = await handler!(req);
    return http.StreamedResponse(
      Stream.fromIterable([utf8.encode(response.body)]),
      response.statusCode,
      contentLength: response.contentLength,
      headers: response.headers,
    );
  }
}

void main() {
  group('EmbeddingService', () {
    group('constructor', () {
      test('stores apiKey', () {
        final service = EmbeddingService(apiKey: 'test-key');
        addTearDown(service.dispose);
        expect(service.apiKey, 'test-key');
      });
    });

    group('embed', () {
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
        final service = EmbeddingService(
          apiKey: 'k',
          baseUrl: 'https://api.example.com',
          httpClient: client,
        );

        final result = await service.embed(text: 'hello', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(
          attempted,
          hasLength(1),
          reason: 'exactly one request, to the validated provider host',
        );
        expect(attempted.single.url.host, isNot('127.0.0.1'));
      });

      test('returns embedding on successful response', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/embeddings');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['model'], 'text-embedding-3-small');
          expect(body['input'], 'Hello world');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.1, 0.2, 0.3, 0.4, 0.5]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'test-key',
          httpClient: client,
        );
        final result = await service.embed(
          text: 'Hello world',
          modelId: 'text-embedding-3-small',
        );
        expect(result.isSuccess, isTrue);
        expect(result.data, [0.1, 0.2, 0.3, 0.4, 0.5]);
      });

      test('returns failure on API error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Server Error', 500);

        final service = EmbeddingService(
          apiKey: 'key',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
      });

      test('handles empty embedding', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async {
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': []}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'key',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('empty embedding vector'));
        expect(result.data, isNull);
      });

      test('returns failure for empty direct embedding', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          jsonEncode({'embedding': []}),
          200,
          headers: {'Content-Type': 'application/json'},
        );

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('empty embedding vector'));
      });

      test('returns failure for empty batch embedding', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          jsonEncode({
            'embeddings': [[]],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('empty embedding vector'));
      });
    });

    group('Ollama provider', () {
      test('sends request to localhost Ollama', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'localhost');
          expect(request.url.port, 11434);
          expect(request.url.path, '/api/embeddings');
          expect(request.headers.containsKey('Authorization'), isFalse);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['model'], 'nomic-embed-text');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [1.0, 2.0, 3.0]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          httpClient: client,
        );
        final result = await service.embed(text: 'Test', modelId: 'nomic-embed-text');
        expect(result.isSuccess, isTrue);
        expect(result.data, [1.0, 2.0, 3.0]);
      });

      test('strips a trailing slash from the Ollama baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-ollama.local');
          expect(request.url.path, '/api/embeddings');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.5]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          baseUrl: 'https://my-ollama.local/',
          httpClient: client,
        );
        final result = await service.embed(text: 'T', modelId: 'm');
        expect(result.isSuccess, isTrue);
      });

      test('uses custom baseUrl for Ollama', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-ollama.local');
          expect(request.url.path, '/api/embeddings');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.5]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          baseUrl: 'https://my-ollama.local',
          httpClient: client,
        );
        final result = await service.embed(text: 'T', modelId: 'm');
        expect(result.isSuccess, isTrue);
        expect(result.data, [0.5]);
      });

      test('sends prompt field for Ollama legacy endpoint', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['model'], 'nomic-embed-text');
          expect(body['prompt'], 'Hello Ollama');
          expect(body.containsKey('input'), isFalse);
          return http.Response(
            jsonEncode({'embedding': [1.0, 2.0, 3.0]}),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          httpClient: client,
        );
        final result = await service.embed(
          text: 'Hello Ollama',
          modelId: 'nomic-embed-text',
        );
        expect(result.isSuccess, isTrue);
        expect(result.data, [1.0, 2.0, 3.0]);
      });

      test('parses Ollama legacy top-level embedding response', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          jsonEncode({
            'model': 'nomic-embed-text',
            'embedding': [0.25, 0.5, 0.75],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          httpClient: client,
        );
        final result = await service.embed(text: 'Test', modelId: 'm');
        expect(result.isSuccess, isTrue);
        expect(result.data, [0.25, 0.5, 0.75]);
      });

      test('parses Ollama newer embeddings array response', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          jsonEncode({
            'model': 'm',
            'embeddings': [
              [0.4, 0.6]
            ],
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          httpClient: client,
        );
        final result = await service.embed(text: 'Test', modelId: 'm');
        expect(result.isSuccess, isTrue);
        expect(result.data, [0.4, 0.6]);
      });

      test('fails gracefully on unrecognized Ollama response shape',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          jsonEncode({'model': 'm'}),
          200,
          headers: {'Content-Type': 'application/json'},
        );

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.ollama,
          httpClient: client,
        );
        final result = await service.embed(text: 'Test', modelId: 'm');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('unrecognized response shape'));
      });

      test('fails gracefully on empty OpenAI data array', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
          jsonEncode({'data': []}),
          200,
          headers: {'Content-Type': 'application/json'},
        );

        final service = EmbeddingService(
          apiKey: 'key',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('unrecognized response shape'));
      });
    });

    group('OpenAI provider', () {
      test('sends request to OpenAI API', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'api.openai.com');
          expect(request.url.path, '/v1/embeddings');
          expect(request.headers['Authorization'], 'Bearer test-openai-key');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['model'], 'text-embedding-ada-002');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.1, 0.2]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'test-openai-key',
          provider: LlmProvider.openAI,
          httpClient: client,
        );
        final result = await service.embed(text: 'Hello', modelId: 'text-embedding-ada-002');
        expect(result.isSuccess, isTrue);
        expect(result.data, [0.1, 0.2]);
      });

      test('strips a trailing slash from the OpenAI baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-openai.local');
          expect(request.url.path, '/v1/embeddings');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.9]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'key',
          provider: LlmProvider.openAI,
          baseUrl: 'https://my-openai.local/v1/',
          httpClient: client,
        );
        final result = await service.embed(text: 'T', modelId: 'm');
        expect(result.isSuccess, isTrue);
      });

      test('uses custom baseUrl for OpenAI', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-openai.local');
          expect(request.url.path, '/v1/embeddings');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.9]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'key',
          provider: LlmProvider.openAI,
          baseUrl: 'https://my-openai.local/v1',
          httpClient: client,
        );
        final result = await service.embed(text: 'T', modelId: 'm');
        expect(result.isSuccess, isTrue);
        expect(result.data, [0.9]);
      });
    });

    group('custom provider routing (#985, #1030)', () {
      test('custom without base URL sends no request and fails closed',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) async =>
            http.Response('must not be called', 200);

        final service = EmbeddingService(
          apiKey: 'sk-custom-secret',
          provider: LlmProvider.custom,
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Base URL required'));
        expect(client.callCount, 0,
            reason: 'The custom key must never reach api.openai.com');
      });

      test('custom at http localhost without a key embeds locally', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.scheme, 'http');
          expect(request.url.host, 'localhost');
          expect(request.url.port, 1234);
          expect(request.headers.containsKey('Authorization'), isFalse);
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.7]}
              ]
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: '',
          provider: LlmProvider.custom,
          baseUrl: 'http://localhost:1234/v1',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');

        expect(result.isSuccess, isTrue);
        expect(result.data, [0.7]);
        expect(client.callCount, 1);
      });

      test('custom at a public plaintext host is still rejected', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async =>
            http.Response('must not be called', 200);

        final service = EmbeddingService(
          apiKey: 'sk-custom-secret',
          provider: LlmProvider.custom,
          baseUrl: 'http://example.com/v1',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Insecure or invalid provider endpoint'));
        expect(client.callCount, 0);
      });
    });

    group('OpenRouter with custom baseUrl', () {
      test('strips a trailing slash from the OpenRouter baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'custom-openrouter.local');
          expect(request.url.path, '/api/v1/embeddings');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.3]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'key',
          provider: LlmProvider.openRouter,
          baseUrl: 'https://custom-openrouter.local/api/v1/',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isSuccess, isTrue);
      });

      test('uses custom baseUrl for OpenRouter', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'custom-openrouter.local');
          expect(request.url.path, '/api/v1/embeddings');
          expect(request.headers['HTTP-Referer'], 'StudyKing');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.3, 0.6, 0.9]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'key',
          provider: LlmProvider.openRouter,
          baseUrl: 'https://custom-openrouter.local/api/v1',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isSuccess, isTrue);
        expect(result.data, [0.3, 0.6, 0.9]);
      });
    });

    group('Custom provider', () {
      test('fails closed without sending the key when baseUrl is empty',
          () async {
        final client = _FakeHttpClient();
        client.handler =
            (_) async => http.Response('must never be called', 500);

        final service = EmbeddingService(
          apiKey: 'custom-secret',
          provider: LlmProvider.custom,
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(result.error, 'Base URL required for custom provider');
        expect(client.requests, isEmpty,
            reason: 'the custom key must never be sent to a substituted host');
      });

      test('uses the explicit custom baseUrl', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'my-custom.local');
          expect(request.url.path, '/v1/embeddings');
          expect(request.headers['Authorization'], 'Bearer custom-secret');
          return http.Response(
            jsonEncode({
              'data': [
                {'embedding': [1.0, 2.0]}
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'custom-secret',
          provider: LlmProvider.custom,
          baseUrl: 'https://my-custom.local/v1',
          httpClient: client,
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');
        expect(result.isSuccess, isTrue);
        expect(result.data, [1.0, 2.0]);
        expect(client.requests, hasLength(1));
      });
    });

    group('request timeout', () {
      test('returns a failure instead of hanging when the request never completes',
          () async {
        final client = _FakeHttpClient();
        client.handler = (_) => Completer<http.Response>().future;

        final service = EmbeddingService(
          apiKey: 'key',
          httpClient: client,
          requestTimeout: const Duration(milliseconds: 50),
        );
        final result = await service.embed(text: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(result.error, 'Embedding request timed out');
      });
    });

    group('http client lifecycle', () {
      test('does not close a caller-injected client', () {
        final client = _FakeHttpClient();
        final service = EmbeddingService(apiKey: 'key', httpClient: client);

        service.dispose();

        expect(
          client.closed,
          isFalse,
          reason: 'an injected client stays owned by its caller',
        );
      });

      test('closes an internally created client on dispose', () {
        final client = _FakeHttpClient();
        final service = EmbeddingService(
          apiKey: 'key',
          httpClientFactory: () => client,
        );

        service.dispose();

        expect(client.closed, isTrue);
      });
    });

    group('usage metering', () {
      http.Response embeddingResponse({Map<String, dynamic>? usage}) =>
          http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.1, 0.2]}
              ],
              if (usage != null) 'usage': usage,
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );

      test('records prompt tokens under the embeddings task type', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => embeddingResponse(
              usage: {'prompt_tokens': 7, 'total_tokens': 7},
            );
        final meter = LlmUsageMeter();
        addTearDown(meter.dispose);
        final service = EmbeddingService(
          apiKey: 'key',
          httpClient: client,
          usageMeter: meter,
        );

        final result = await service.embed(
          text: 'Hello world',
          modelId: 'text-embedding-3-small',
        );

        expect(result.isSuccess, isTrue);
        final records = meter.getRecords();
        expect(records, hasLength(1));
        expect(records.single.feature, 'embeddings');
        expect(records.single.modelId, 'text-embedding-3-small');
        expect(records.single.inputTokens, 7);
        expect(records.single.outputTokens, 0);
        expect(records.single.taskType, 'embeddings');
      });

      test('records nothing when the response has no usage', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => embeddingResponse();
        final meter = LlmUsageMeter();
        addTearDown(meter.dispose);
        final service = EmbeddingService(
          apiKey: 'key',
          httpClient: client,
          usageMeter: meter,
        );

        final result = await service.embed(text: 'Hi', modelId: 'm');

        expect(result.isSuccess, isTrue);
        expect(meter.getRecords(), isEmpty);
      });

      test('records nothing when the request fails', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Server Error', 500);
        final meter = LlmUsageMeter();
        addTearDown(meter.dispose);
        final service = EmbeddingService(
          apiKey: 'key',
          httpClient: client,
          usageMeter: meter,
        );

        final result = await service.embed(text: 'Hi', modelId: 'm');

        expect(result.isFailure, isTrue);
        expect(meter.getRecords(), isEmpty);
      });
    });

    group('OpenCode Go provider', () {
      test('posts embeddings to opencode go openai/v1/embeddings with headers', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'POST');
          expect(
            request.url.toString(),
            'https://opencode.ai/inference/go/openai/v1/embeddings',
          );
          expect(request.headers['Authorization'], 'Bearer oc_sk_test');
          expect(request.headers['User-Agent'], 'StudyKing/1.0');
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'embedding': [0.1, 0.2, 0.3],
                },
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = EmbeddingService(
          apiKey: 'oc_sk_test',
          provider: LlmProvider.openCodeGo,
          httpClient: client,
        );
        final result = await service.embed(
          text: 'Hello Go',
          modelId: 'text-embedding-3-small',
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, [0.1, 0.2, 0.3]);
      });
    });
  });
}
