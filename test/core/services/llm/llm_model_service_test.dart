import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/services/llm/llm_model_service.dart';

class _FakeHttpClient extends http.BaseClient {
  Future<http.Response> Function(http.Request)? handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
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
  group('AiModel', () {
    group('constructor', () {
      test('creates with required fields', () {
        final model = AiModel(id: 'test-model', name: 'Test Model', provider: 'TestProvider');
        expect(model.id, 'test-model');
        expect(model.name, 'Test Model');
        expect(model.provider, 'TestProvider');
        expect(model.contextLength, isNull);
        expect(model.pricing, isNull);
      });

      test('creates with optional fields', () {
        final model = AiModel(
          id: 'test',
          name: 'Test',
          provider: 'P',
          contextLength: '8192',
          pricing: '0.01',
        );
        expect(model.contextLength, '8192');
        expect(model.pricing, '0.01');
      });
    });

    group('fromOllama', () {
      test('parses model name correctly', () {
        final data = {'name': 'llama3.2:latest'};
        final model = AiModel.fromOllama(data);
        expect(model.id, 'llama3.2:latest');
        expect(model.name, 'llama3.2 latest');
        expect(model.provider, 'Ollama');
        expect(model.contextLength, isNull);
        expect(model.pricing, isNull);
      });

      test('handles missing name field', () {
        final data = <String, dynamic>{};
        final model = AiModel.fromOllama(data);
        expect(model.id, 'unknown');
        expect(model.name, 'unknown');
        expect(model.provider, 'Ollama');
      });

      test('strips colons and hyphens from name', () {
        final data = {'name': 'mistral-7b:instruct-q4'};
        final model = AiModel.fromOllama(data);
        expect(model.name, 'mistral 7b instruct q4');
        expect(model.provider, 'Ollama');
      });
    });

    group('fromOpenAI', () {
      test('parses model with id', () {
        final data = {'id': 'gpt-4o'};
        final model = AiModel.fromOpenAI(data);
        expect(model.id, 'gpt-4o');
        expect(model.name, 'gpt 4o');
        expect(model.provider, 'OpenAI');
        expect(model.contextLength, isNull);
        expect(model.pricing, isNull);
      });

      test('handles underscores in id', () {
        final data = {'id': 'text_embedding_3_large'};
        final model = AiModel.fromOpenAI(data);
        expect(model.name, 'text embedding 3 large');
      });

      test('handles missing id field', () {
        final data = <String, dynamic>{};
        final model = AiModel.fromOpenAI(data);
        expect(model.id, 'unknown');
        expect(model.name, 'unknown');
        expect(model.provider, 'OpenAI');
      });
    });

    group('fromOpenRouter', () {
      test('parses complete data with all fields', () {
        final data = {
          'id': 'openrouter/test-model',
          'name': 'Test Model',
          'context_length': 8192,
          'pricing': {'prompt': '0.01'},
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.id, 'openrouter/test-model');
        expect(model.name, 'Test Model');
        expect(model.contextLength, '8192');
        expect(model.pricing, '0.01');
      });

      test('derives name from id when name is null', () {
        final data = {'id': 'openrouter/gpt-4'};
        final model = AiModel.fromOpenRouter(data);
        expect(model.name, 'gpt 4');
      });

      test('derives name from id with colons and hyphens', () {
        final data = {'id': 'openrouter/claude-3:opus'};
        final model = AiModel.fromOpenRouter(data);
        expect(model.name, 'claude 3opus');
      });

      test('uses Unknown provider when no provider data', () {
        final data = {'id': 'test-model', 'name': 'Test'};
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, 'Unknown');
      });

      test('extracts provider from providers map', () {
        final data = {
          'id': 'test-id',
          'name': 'Test',
          'providers': {
            'some-key': {'id': 'CustomProvider'},
          },
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, 'CustomProvider');
      });

      test('uses Unknown when providers map is empty', () {
        final data = {'id': 'test-id', 'name': 'Test', 'providers': <String, dynamic>{}};
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, 'Unknown');
      });

      test('handles null providers key in map', () {
        final data = {
          'id': 'test/model',
          'name': 'Test Model',
          'providers': null,
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, equals('Unknown'));
      });

      test('handles empty provider map type', () {
        final data = {
          'id': 'test/model',
          'name': 'Test Model',
          'providers': <String, String>{},
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, equals('Unknown'));
      });

      test('sets default id to unknown when id is null', () {
        final data = <String, dynamic>{};
        final model = AiModel.fromOpenRouter(data);
        expect(model.id, 'unknown');
      });

      test('handles null context_length and pricing', () {
        final data = {'id': 'm', 'name': 'M'};
        final model = AiModel.fromOpenRouter(data);
        expect(model.contextLength, isNull);
        expect(model.pricing, isNull);
      });
    });

    group('fromId', () {
      test('creates from simple id', () {
        final model = AiModel.fromId('gpt-4');
        expect(model.id, 'gpt-4');
        expect(model.name, 'gpt 4');
        expect(model.provider, 'Unknown');
      });

      test('creates from provider/id format', () {
        final model = AiModel.fromId('openrouter/gpt-4-turbo');
        expect(model.id, 'openrouter/gpt-4-turbo');
        expect(model.name, 'gpt 4 turbo');
      });

      test('handles id with special characters', () {
        final model = AiModel.fromId('provider:model-v2.0');
        expect(model.name, equals('providermodel v2.0'));
      });
    });

    group('equality', () {
      test('equal models are equal', () {
        final a = AiModel(id: 'm1', name: 'M1', provider: 'P');
        final b = AiModel(id: 'm1', name: 'M1', provider: 'P');
        expect(a, equals(b));
      });

      test('different models are not equal', () {
        final a = AiModel(id: 'm1', name: 'M1', provider: 'P');
        final b = AiModel(id: 'm2', name: 'M2', provider: 'P');
        expect(a, isNot(equals(b)));
      });

      test('hashCode consistent with equality', () {
        final a = AiModel(id: 'm1', name: 'M1', provider: 'P');
        final b = AiModel(id: 'm1', name: 'M1', provider: 'P');
        expect(a.hashCode, equals(b.hashCode));
      });
    });

    group('toString', () {
      test('returns formatted string', () {
        final model = AiModel(id: 'test-id', name: 'Test Name', provider: 'TestProv');
        expect(model.toString(), 'AiModel(id: test-id, name: Test Name, provider: TestProv)');
      });
    });
  });

  group('ModelListingService', () {
    group('fetchAvailableModels', () {
      test('returns list of models on success', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'GET');
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'model-a', 'name': 'Model A'},
                {'id': 'model-b', 'name': 'Model B'},
              ],
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        };

        final service = ModelListingService(apiKey: 'test_key', httpClient: client);
        final result = await service.fetchAvailableModels();
        expect(result.data!.length, 2);
        expect(result.data![0].id, 'model-a');
        expect(result.data![1].id, 'model-b');
      });

      test('returns failure on API error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Not Found', 404);

        final service = ModelListingService(apiKey: 'key', httpClient: client);
        final result = await service.fetchAvailableModels();
        expect(result.isFailure, isTrue);
        expect(result.data, isNull);
        expect(result.error, contains('404'));
      });

      test('returns empty success for a verified-empty 200', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(jsonEncode({'data': []}), 200);

        final service = ModelListingService(apiKey: 'key', httpClient: client);
        final result = await service.fetchAvailableModels();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('returns failure on a malformed 200 body', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('not valid json {{{', 200);

        final service = ModelListingService(apiKey: 'key', httpClient: client);
        final result = await service.fetchAvailableModels();
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.malformedResponse);
      });

      test('returns failure when a 200 body has no model list', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(jsonEncode({'error': 'nope'}), 200);

        final service = ModelListingService(apiKey: 'key', httpClient: client);
        final result = await service.fetchAvailableModels();
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.malformedResponse);
      });

      test('returns failure on network error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw Exception('Connection failed');

        final service = ModelListingService(apiKey: 'key', httpClient: client);
        final result = await service.fetchAvailableModels();
        expect(result.isFailure, isTrue);
    });

    // Every provider path must propagate a non-200 as a failure: an empty
    // list is reserved for a verified-empty 200.
    final providerCases =
        <String, ModelListingService Function(_FakeHttpClient)>{
      'Ollama': (client) => ModelListingService(
            apiKey: 'key',
            httpClient: client,
            provider: LlmProvider.ollama,
          ),
      'OpenAI': (client) => ModelListingService(
            apiKey: 'key',
            httpClient: client,
            provider: LlmProvider.openAI,
          ),
      'OpenRouter': (client) => ModelListingService(
            apiKey: 'key',
            httpClient: client,
            provider: LlmProvider.openRouter,
          ),
      'OpenCode Go': (client) => ModelListingService(
            apiKey: 'key',
            httpClient: client,
            provider: LlmProvider.openCodeGo,
          ),
      'custom': (client) => ModelListingService(
            apiKey: 'key',
            baseUrl: 'https://models.example',
            httpClient: client,
            provider: LlmProvider.custom,
          ),
    };
    for (final entry in providerCases.entries) {
      for (final status in [401, 503]) {
        test('${entry.key} HTTP $status yields failure, not empty success',
            () async {
          final client = _FakeHttpClient();
          client.handler = (_) async => http.Response('provider error', status);

          final result = await entry.value(client).fetchAvailableModels();

          expect(result.isFailure, isTrue);
          expect(result.error, contains('$status'));
        });
      }
    }
    });

    group('getModelById', () {
      test('finds model by id in list', () {
        final models = [
          AiModel(id: 'model-1', name: 'Model 1', provider: 'P'),
          AiModel(id: 'model-2', name: 'Model 2', provider: 'P'),
        ];
        final service = ModelListingService(apiKey: 'key');
        final result = service.getModelById('model-1', models);
        expect(result.isSuccess, isTrue);
        expect(result.data?.id, 'model-1');
        expect(result.data?.name, 'Model 1');
      });

      test('returns modelNotFound failure when id not found', () {
        final models = [AiModel(id: 'model-1', name: 'Model 1', provider: 'P')];
        final service = ModelListingService(apiKey: 'key');
        final result = service.getModelById('unknown-model', models);
        expect(result.isFailure, isTrue);
        expect(result.error, contains('unknown-model'));
        expect(result.errorKind, ResultErrorKind.modelNotFound);
      });

      test('handles empty list', () {
        final service = ModelListingService(apiKey: 'key');
        final result = service.getModelById('model1', []);
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.modelNotFound);
      });

      test('returns first match when duplicate ids', () {
        final models = [
          AiModel(id: 'model1', name: 'Model 1', provider: 'Provider A'),
          AiModel(id: 'model1', name: 'Model 1 Duplicate', provider: 'Provider B'),
        ];
        final service = ModelListingService(apiKey: 'key');
        final result = service.getModelById('model1', models);
        expect(result.isSuccess, isTrue);
        expect(result.data?.provider, 'Provider A');
      });
    });

    group('fetchAvailableModels with Ollama provider', () {
      test('returns Ollama models on success', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.path, '/api/tags');
          expect(request.headers.containsKey('Authorization'), isFalse);
          return http.Response(
            jsonEncode({
              'models': [
                {'name': 'llama3.2'},
                {'name': 'mistral:7b'},
              ],
            }),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        final result = await service.fetchAvailableModels();
        expect(result.data!.length, 2);
        expect(result.data![0].id, 'llama3.2');
        expect(result.data![0].provider, 'Ollama');
        expect(result.data![1].id, 'mistral:7b');
        expect(result.data![1].provider, 'Ollama');
      });

      test('returns failure on Ollama API error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Error', 500);

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        final result = await service.fetchAvailableModels();
        expect(result.isFailure, isTrue);
        expect(result.error, contains('500'));
      });

      test('returns empty success for a verified-empty Ollama 200', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(jsonEncode({'models': []}), 200);

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        final result = await service.fetchAvailableModels();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });
    });

    group('fetchAvailableModels with OpenAI provider', () {
      test('returns OpenAI models on success', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.path, '/v1/models');
          expect(request.headers['Authorization'], 'Bearer test_key');
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'gpt-4o'},
                {'id': 'gpt-4o-mini'},
              ],
            }),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'test_key',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result = await service.fetchAvailableModels();
        expect(result.data!.length, 2);
        expect(result.data![0].id, 'gpt-4o');
        expect(result.data![0].provider, 'OpenAI');
        expect(result.data![1].id, 'gpt-4o-mini');
        expect(result.data![1].provider, 'OpenAI');
      });

      test('returns failure on OpenAI API error', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response('Unauthorized', 401);

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result = await service.fetchAvailableModels();
        expect(result.isFailure, isTrue);
        expect(result.error, contains('401'));
        expect(result.errorKind, ResultErrorKind.auth);
      });

      test('returns empty success for a verified-empty OpenAI 200', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(jsonEncode({'data': []}), 200);

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result = await service.fetchAvailableModels();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });
    });

    group('fetchAvailableModels with explicit provider parameter', () {
      test('uses provider parameter over constructor provider', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.path, '/api/tags');
          return http.Response(
            jsonEncode({'models': [{'name': 'model'}]}),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        final result = await service.fetchAvailableModels(provider: LlmProvider.ollama);
        expect(result.data!.length, 1);
      });
    });

    group('_effectiveBaseUrl behavior', () {
      test('uses custom baseUrl for Ollama when provided', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'custom.openrouter.local');
          expect(request.url.path, '/api/tags');
          return http.Response(
            jsonEncode({'models': [{'name': 'm'}]}),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'key',
          baseUrl: 'https://custom.openrouter.local',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        final result = await service.fetchAvailableModels();
        expect(result.data!.length, 1);
      });

      test('uses Ollama default baseUrl with Ollama provider', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'localhost');
          expect(request.url.port, 11434);
          return http.Response(
            jsonEncode({'models': [{'name': 'm'}]}),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        final result = await service.fetchAvailableModels();
        expect(result.data!.length, 1);
      });

      test('uses OpenAI default baseUrl with OpenAI provider', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'api.openai.com');
          return http.Response(
            jsonEncode({'data': [{'id': 'gpt-4'}]}),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result = await service.fetchAvailableModels();
        expect(result.data!.length, 1);
      });
    });

    group('validated URL is the requested URL (#1032)', () {
      test('configured OpenRouter base URL is actually requested', () async {
        Uri? requestedUrl;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requestedUrl = request.url;
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'gw-model', 'name': 'Gateway Model'},
              ],
            }),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'test_key',
          baseUrl: 'https://gateway.example.com/v1',
          httpClient: client,
          provider: LlmProvider.openRouter,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isSuccess, isTrue);
        expect(result.data!.single.id, 'gw-model');
        expect(requestedUrl, isNotNull);
        expect(requestedUrl!.host, 'gateway.example.com');
        expect(requestedUrl!.path, '/v1/models');
      });

      test('explicit provider override targets that provider host', () async {
        Uri? requestedUrl;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requestedUrl = request.url;
          return http.Response(
            jsonEncode({'models': [{'name': 'm'}]}),
            200,
          );
        };

        // Constructor provider is OpenAI, but the call overrides to Ollama:
        // guard and request must both resolve to the Ollama host, not
        // api.openai.com.
        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result =
            await service.fetchAvailableModels(provider: LlmProvider.ollama);

        expect(result.isSuccess, isTrue);
        expect(requestedUrl!.host, 'localhost');
        expect(requestedUrl!.port, 11434);
        expect(requestedUrl!.path, '/api/tags');
      });

      test('explicit OpenRouter override over Ollama constructor succeeds',
          () async {
        Uri? requestedUrl;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requestedUrl = request.url;
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'or-model', 'name': 'OR Model'},
              ],
            }),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        final result = await service
            .fetchAvailableModels(provider: LlmProvider.openRouter);

        expect(result.isSuccess, isTrue);
        expect(requestedUrl!.host, 'openrouter.ai');
        expect(requestedUrl!.path, '/api/v1/models');
      });

      test('stale insecure configured URL fails closed without a request',
          () async {
        var requested = false;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requested = true;
          return http.Response(jsonEncode({'data': []}), 200);
        };

        // A stale http://localhost base URL left over from another provider
        // is the URL that would be requested for OpenRouter now, so the
        // guard rejects it and no request goes anywhere.
        final service = ModelListingService(
          apiKey: 'key',
          baseUrl: 'http://localhost:11434',
          httpClient: client,
          provider: LlmProvider.openRouter,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isFailure, isTrue);
        expect(requested, isFalse);
      });
    });

    group('custom provider without base URL', () {
      test('returns failure without performing any HTTP request', () async {
        var requested = false;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requested = true;
          return http.Response(jsonEncode({'data': []}), 200);
        };

        final service = ModelListingService(
          apiKey: 'sk-custom-secret-428',
          httpClient: client,
          provider: LlmProvider.custom,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Base URL'));
        expect(requested, isFalse,
            reason: 'No request may be sent, so the custom key can never '
                'reach another provider host');
      });

      test('explicit provider override to custom also fails without a request',
          () async {
        var requested = false;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requested = true;
          return http.Response(jsonEncode({'data': []}), 200);
        };

        final service = ModelListingService(
          apiKey: 'sk-custom-secret-428',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result =
            await service.fetchAvailableModels(provider: LlmProvider.custom);

        expect(result.isFailure, isTrue);
        expect(requested, isFalse);
      });

      test('custom key with explicit baseUrl goes to that host only', () async {
        const rawKey = 'sk-custom-secret-428';
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.host, 'models.example');
          expect(request.url.host, isNot('openrouter.ai'));
          expect(request.headers['Authorization'], 'Bearer $rawKey');
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'custom-model'},
              ],
            }),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: rawKey,
          baseUrl: 'https://models.example',
          httpClient: client,
          provider: LlmProvider.custom,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isSuccess, isTrue);
        expect(result.data!.length, 1);
        expect(result.data![0].id, 'custom-model');
      });
    });

    group('fromOpenAICompatible metadata', () {
      test('derives the name from the id when name is blank', () {
        final model =
            AiModel.fromOpenAICompatible({'id': 'my_model-x', 'name': '  '});
        expect(model.name, 'my model x');
      });

      test('reads vision support from architecture input_modalities', () {
        final vision = AiModel.fromOpenAICompatible({
          'id': 'm',
          'architecture': {
            'input_modalities': ['text', 'image'],
          },
        });
        expect(vision.supportsVision, isTrue);

        final textOnly = AiModel.fromOpenAICompatible({
          'id': 'm',
          'architecture': {
            'input_modalities': ['text'],
          },
        });
        expect(textOnly.supportsVision, isFalse);
      });

      test('reads vision support from the architecture modality string', () {
        expect(
          AiModel.fromOpenAICompatible({
            'id': 'm',
            'architecture': {'modality': 'text+image->text'},
          }).supportsVision,
          isTrue,
        );
        expect(
          AiModel.fromOpenAICompatible({
            'id': 'm',
            'architecture': {'modality': 'text->text'},
          }).supportsVision,
          isFalse,
        );
        expect(
          AiModel.fromOpenAICompatible({
            'id': 'm',
            'architecture': {'modality': ''},
          }).supportsVision,
          isNull,
        );
      });

      test('unknown modality shapes stay unknown instead of guessing', () {
        expect(
          AiModel.fromOpenAICompatible({
            'id': 'm',
            'modalities': {'input': 'text'},
          }).supportsVision,
          isNull,
        );
        expect(
          AiModel.fromOpenAICompatible({
            'id': 'm',
            'architecture': <String, dynamic>{},
          }).supportsVision,
          isNull,
        );
      });

      test('tolerates null context and pricing fields', () {
        final model = AiModel.fromOpenAICompatible({
          'id': 'm',
          'limit': {'context': null},
          'cost': {
            'text': {
              'input': {'price': null},
            },
          },
        });
        expect(model.contextLength, isNull);
        expect(model.pricing, isNull);
      });
    });

    group('OpenCode Go provider', () {
      test('fromOpenCodeGo parses metadata including name, context, pricing, and vision', () {
        final visionModel = AiModel.fromOpenCodeGo({
          'id': 'deepseek-v4.1-flash',
          'name': 'DeepSeek V4.1 Flash 1214',
          'type': 'chat',
          'modalities': {
            'input': ['text', 'image/jpeg', 'image/png'],
            'output': ['text'],
          },
          'limit': {'context': 1000000, 'output': 384000},
          'cost': {
            'text': {
              'input': {'price': 0.15},
            },
          },
        });
        expect(visionModel.id, 'deepseek-v4.1-flash');
        expect(visionModel.name, 'DeepSeek V4.1 Flash 1214');
        expect(visionModel.provider, 'OpenCode Go');
        expect(visionModel.contextLength, '1000000');
        expect(visionModel.pricing, '0.15');
        expect(visionModel.supportsVision, isTrue);

        final textOnlyModel = AiModel.fromOpenCodeGo({
          'id': 'glm-5.3',
          'name': 'GLM-5.3',
          'type': 'chat',
          'modalities': {
            'input': ['text'],
            'output': ['text'],
          },
        });
        expect(textOnlyModel.supportsVision, isFalse);

        final unknownModalityModel = AiModel.fromOpenCodeGo({
          'id': 'custom-go-model',
        });
        expect(unknownModalityModel.supportsVision, isNull);
      });

      test('fetches chat models from opencode go endpoint and excludes non-chat models', () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.method, 'GET');
          expect(request.url.toString(), 'https://opencode.ai/inference/go/openai/v1/models');
          expect(request.headers['Authorization'], 'Bearer oc_sk_test');
          expect(request.headers['User-Agent'], 'StudyKing/1.0');
          return http.Response(
            jsonEncode({
              'object': 'list',
              'data': [
                {'id': 'kimi-k3', 'name': 'Kimi K3', 'type': 'chat'},
                {'id': 'iceman-contributor-free', 'name': 'Iceman Contributor Free', 'type': 'chat'},
                {'id': 'text-embedding-3-small', 'name': 'text-embedding-3-small', 'type': 'embedding'},
                {'id': 'jev-1.14', 'name': 'Jev 1.14', 'type': 'decision'},
              ],
            }),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: 'oc_sk_test',
          httpClient: client,
          provider: LlmProvider.openCodeGo,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((m) => m.id).toList(), [
          'kimi-k3',
          'iceman-contributor-free',
        ]);
        expect(result.data!.first.provider, 'OpenCode Go');
      });

      test('normalizes /chat/completions and bare /inference/go base URLs', () async {
        final requestedUrls = <String>[];
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requestedUrls.add(request.url.toString());
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'kimi-k3', 'name': 'Kimi K3', 'type': 'chat'},
              ],
            }),
            200,
          );
        };

        final fromCompletions = ModelListingService(
          apiKey: 'oc_sk_test',
          baseUrl: 'https://opencode.ai/inference/go/openai/v1/chat/completions',
          httpClient: client,
          provider: LlmProvider.openCodeGo,
        );
        final fromRoot = ModelListingService(
          apiKey: 'oc_sk_test',
          baseUrl: 'https://opencode.ai/inference/go',
          httpClient: client,
          provider: LlmProvider.openCodeGo,
        );

        await fromCompletions.fetchAvailableModels();
        await fromRoot.fetchAvailableModels();

        expect(requestedUrls, [
          'https://opencode.ai/inference/go/openai/v1/models',
          'https://opencode.ai/inference/go/openai/v1/models',
        ]);
      });
    });
  });
}
