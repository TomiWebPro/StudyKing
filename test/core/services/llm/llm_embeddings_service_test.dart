import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';

class _FakeHttpClient extends http.BaseClient {
  Future<http.Response> Function(http.Request)? handler;
  int callCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    callCount++;
    final req = request is http.Request
        ? request
        : http.Request(request.method, request.url)
          ..headers.addAll(request.headers);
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
        expect(service.apiKey, 'test-key');
      });
    });

    group('embed', () {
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
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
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
  });
}
