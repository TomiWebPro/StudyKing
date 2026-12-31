import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/services/llm/llm_model_service.dart';

class _FakeHttpClient extends http.BaseClient {
  Future<http.Response> Function(http.Request)? handler;
  int closeCount = 0;

  @override
  void close() {
    closeCount++;
  }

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

/// Fake client whose body streams past any sane byte ceiling and records
/// whether the reader cancelled it (#3764).
class _OversizeStreamHttpClient extends http.BaseClient {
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
        const pricing = TokenPricingConfig(inputCostPerToken: 0.01);
        final model = AiModel(
          id: 'test',
          name: 'Test',
          provider: 'P',
          contextLength: '8192',
          pricing: pricing,
        );
        expect(model.contextLength, '8192');
        expect(model.pricing, same(pricing));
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

      test('chat model is chat capable', () {
        final model = AiModel.fromOllama({'name': 'llama3.2:latest'});
        expect(model.isChatCapable, isTrue);
      });

      test('flags embedding families as non-chat (#2580)', () {
        for (final id in [
          'nomic-embed-text:latest',
          'mxbai-embed-large',
          'all-minilm:l6-v2',
          'bge-m3:latest',
        ]) {
          final model = AiModel.fromOllama({'name': id});
          expect(model.isChatCapable, isFalse, reason: '$id is not a chat model');
        }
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

      test('chat model is chat capable', () {
        expect(AiModel.fromOpenAI({'id': 'gpt-4o'}).isChatCapable, isTrue);
      });

      test('flags embedding, tts, whisper, image and moderation models as non-chat (#2580)', () {
        for (final id in [
          'text-embedding-3-small',
          'text-embedding-ada-002',
          'tts-1-hd',
          'whisper-1',
          'dall-e-3',
          'omni-moderation-latest',
          'text-moderation-latest',
        ]) {
          final model = AiModel.fromOpenAI({'id': id});
          expect(model.isChatCapable, isFalse, reason: '$id is not a chat model');
        }
      });
    });

    group('fromOpenRouter', () {
      test('parses complete data with all fields', () {
        final data = {
          'id': 'openrouter/test-model',
          'name': 'Test Model',
          'context_length': 8192,
          'pricing': {
            'prompt': '0.01',
            'completion': '0.02',
            'input_cache_read': '0.005',
          },
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.id, 'openrouter/test-model');
        expect(model.name, 'Test Model');
        expect(model.contextLength, '8192');
        expect(model.pricing, isNotNull);
        expect(model.pricing!.inputCostPerToken, 0.01);
        expect(model.pricing!.outputCostPerToken, 0.02);
        expect(model.pricing!.cachedInputCostPerToken, 0.005);
      });

      test('catalog price is null without a completion price', () {
        final data = {
          'id': 'm',
          'pricing': {'prompt': '0.01'},
        };
        expect(AiModel.fromOpenRouter(data).pricing, isNull);
      });

      test('catalog price is null on malformed prices', () {
        final data = {
          'id': 'm',
          'pricing': {'prompt': 'n/a', 'completion': '0.02'},
        };
        expect(AiModel.fromOpenRouter(data).pricing, isNull);
      });

      test('missing cached-input price falls back to the prompt price', () {
        final data = {
          'id': 'm',
          'pricing': {'prompt': '0.01', 'completion': '0.02'},
        };
        final pricing = AiModel.fromOpenRouter(data).pricing!;
        expect(pricing.cachedInputCostPerToken, 0.01);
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
        expect(model.provider, equals('test'));
      });

      test('handles empty provider map type', () {
        final data = {
          'id': 'test/model',
          'name': 'Test Model',
          'providers': <String, String>{},
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, equals('test'));
      });

      test('parses real-shaped OpenRouter payload (#582)', () {
        // Shape returned by https://openrouter.ai/api/v1/models: there is no
        // `providers` key, only the namespaced id and `top_provider` metadata.
        final data = {
          'id': 'anthropic/claude-3.5-sonnet',
          'canonical_slug': 'anthropic/claude-3.5-sonnet',
          'name': 'Anthropic: Claude 3.5 Sonnet',
          'created': 1728413088,
          'description': 'Claude 3.5 Sonnet model',
          'context_length': 200000,
          'architecture': {
            'modality': 'text+image->text',
            'input_modalities': ['text', 'image'],
            'output_modalities': ['text'],
            'tokenizer': 'Claude',
            'instruct_type': null,
          },
          'pricing': {
            'prompt': '0.000003',
            'completion': '0.000015',
            'request': '0',
            'image': '0.00408',
          },
          'top_provider': {
            'context_length': 200000,
            'max_completion_tokens': 8192,
            'is_moderated': false,
          },
          'per_request_limits': null,
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.id, 'anthropic/claude-3.5-sonnet');
        expect(model.name, 'Anthropic: Claude 3.5 Sonnet');
        expect(model.provider, 'anthropic');
        expect(model.provider, isNot('Unknown'));
        expect(model.contextLength, '200000');
        expect(model.pricing, isNotNull);
        expect(model.pricing!.inputCostPerToken, 0.000003);
        expect(model.pricing!.outputCostPerToken, 0.000015);
        // No cached-input price in the payload: cached input is billed at
        // the prompt price, never below it.
        expect(model.pricing!.cachedInputCostPerToken, 0.000003);
      });

      test('providers map takes precedence over id prefix', () {
        final data = {
          'id': 'vendor/model',
          'name': 'Test',
          'providers': {
            'some-key': {'id': 'CustomProvider'},
          },
        };
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, 'CustomProvider');
      });

      test('falls back to Unknown for an id without vendor prefix', () {
        final data = {'id': 'bare-model', 'name': 'Bare'};
        final model = AiModel.fromOpenRouter(data);
        expect(model.provider, 'Unknown');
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

      group('defensive parsing (#1425)', () {
        test('coerces numeric prompt/completion pricing instead of throwing', () {
          final data = {
            'id': 'm',
            'name': 'M',
            'pricing': {'prompt': 0.5, 'completion': 1.5},
          };
          final model = AiModel.fromOpenRouter(data);
          expect(model.pricing!.inputCostPerToken, 0.5);
          expect(model.pricing!.outputCostPerToken, 1.5);
        });

        test('falls back to Unknown when a provider value is not a map', () {
          final data = {
            'id': 'm',
            'providers': {'some-key': 'not-a-map'},
          };
          final model = AiModel.fromOpenRouter(data);
          expect(model.provider, 'Unknown');
        });

        test('survives non-string id and scalar pricing', () {
          final data = {'id': 42, 'pricing': 0.25};
          final model = AiModel.fromOpenRouter(data);
          expect(model.id, '42');
          // Scalar pricing carries no prompt/completion pair, so the
          // catalog price stays unknown rather than half-known.
          expect(model.pricing, isNull);
        });

        test('survives a non-map record', () {
          final model = AiModel.fromOpenRouter('not-a-map');
          expect(model.id, 'unknown');
          expect(model.provider, 'Unknown');
        });
      });

      test('chat model is chat capable', () {
        final model = AiModel.fromOpenRouter({'id': 'anthropic/claude-3', 'name': 'Claude 3'});
        expect(model.isChatCapable, isTrue);
      });

      test('flags embedding models as non-chat (#2580)', () {
        for (final id in [
          'openai/text-embedding-3-small',
          'nomic-ai/nomic-embed-text-v1.5',
        ]) {
          final model = AiModel.fromOpenRouter({'id': id, 'name': id});
          expect(model.isChatCapable, isFalse, reason: '$id is not a chat model');
        }
      });
    });

    group('fromId', () {
      test('creates from simple id', () {
        final model = AiModel.fromId('gpt-4');
        expect(model.id, 'gpt-4');
        expect(model.name, 'gpt 4');
        expect(model.provider, 'Unknown');
        expect(model.vendor, isEmpty);
      });

      test('derives both provider and name from a namespaced id (#582)', () {
        final model = AiModel.fromId('anthropic/claude-3.5-sonnet');
        expect(model.provider, 'anthropic');
        expect(model.name, 'claude 3.5 sonnet');
        expect(model.vendor, 'anthropic');
      });

      test('agrees with fromOpenRouter on provider and name for the same id',
          () {
        const id = 'anthropic/claude-3.5-sonnet';
        final fromId = AiModel.fromId(id);
        final fromOpenRouter = AiModel.fromOpenRouter({'id': id});
        expect(fromOpenRouter.provider, fromId.provider);
        expect(fromOpenRouter.name, fromId.name);
        expect(fromOpenRouter.vendor, fromId.vendor);
      });

      test('creates from provider/id format', () {
        final model = AiModel.fromId('openrouter/gpt-4-turbo');
        expect(model.id, 'openrouter/gpt-4-turbo');
        expect(model.name, 'gpt 4 turbo');
        expect(model.provider, 'openrouter');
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
        expect(a, equals(b)); // equality precondition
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

  group('vendor-prefixed non-chat ids (#4159)', () {
    test('the family prefix is read from the model segment', () {
      for (final id in [
        'whisper-1',
        'openai/whisper-1',
        ' OpenAI/TTS-1 ',
        'openai/text-embedding-3-small',
      ]) {
        expect(AiModel.isChatCapableId(id), isFalse, reason: id);
      }
      expect(AiModel.isChatCapableId('openai/gpt-4o'), isTrue);
      expect(AiModel.isChatCapableId('whisper-labs/gpt-4o'), isTrue);
    });
  });

  group('ModelIdentity', () {
    test('parses vendor and model from a namespaced id', () {
      final identity = ModelIdentity.parse('anthropic/claude-3.5-sonnet');
      expect(identity.vendor, 'anthropic');
      expect(identity.model, 'claude-3.5-sonnet');
      expect(identity.hasVendor, isTrue);
    });

    test('keeps nested segments in the model part', () {
      final identity = ModelIdentity.parse('vendor/family/model');
      expect(identity.vendor, 'vendor');
      expect(identity.model, 'family/model');
    });

    test('treats an unnamespaced id as model only', () {
      final identity = ModelIdentity.parse('gpt-4');
      expect(identity.vendor, isEmpty);
      expect(identity.model, 'gpt-4');
      expect(identity.hasVendor, isFalse);
    });

    test('treats an empty vendor prefix as no vendor', () {
      final identity = ModelIdentity.parse('/model');
      expect(identity.vendor, isEmpty);
      expect(identity.hasVendor, isFalse);
      expect(identity.model, 'model');
    });

    test('displayName normalizes separators', () {
      expect(
        ModelIdentity.parse('v/claude-3:opus_turbo').displayName,
        'claude 3opus turbo',
      );
    });
  });

  group('ModelListingService', () {
    group('fetchAvailableModels', () {
      test('a stalled catalog request returns a timeout failure (#3425)',
          () async {
        final stalled = Completer<http.Response>();
        final client = _FakeHttpClient()..handler = (_) => stalled.future;
        final service = ModelListingService(
          apiKey: 'key',
          httpClient: client,
          requestTimeout: const Duration(milliseconds: 50),
        );

        final result = await service.fetchAvailableModels()
            .timeout(const Duration(seconds: 2));
        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.timeout);
      });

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

        final service = ModelListingService(apiKey: 'key', httpClient: client);
        final result = await service.fetchAvailableModels();

        expect(result.isFailure, isTrue);
        expect(
          attempted,
          hasLength(1),
          reason: 'exactly one request, to the validated provider host',
        );
        expect(attempted.single.url.host, isNot('127.0.0.1'));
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

      test('rejects a body past the byte ceiling', () async {
        final client = _OversizeStreamHttpClient();

        final service =
            ModelListingService(apiKey: 'key', httpClient: client);
        final result = await service.fetchAvailableModels();

        expect(result.isFailure, isTrue);
        expect(result.errorKind, ResultErrorKind.responseTooLarge);
        expect(client.deliveredChunks, lessThan(_OversizeStreamHttpClient.chunkCount));
        expect(client.cancelled, isTrue);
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
        expect(result.data?.name, 'Model 1');
        expect(result.data?.provider, 'Provider A',
            reason: 'firstWhere must keep the first duplicate, not the last');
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

      test('flags embedding models in the listing (#2580)', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
              jsonEncode({
                'data': [
                  {'id': 'gpt-4o'},
                  {'id': 'text-embedding-3-small'},
                ],
              }),
              200,
            );

        final service = ModelListingService(
          apiKey: 'test_key',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result = await service.fetchAvailableModels();

        expect(
          result.data!.firstWhere((m) => m.id == 'gpt-4o').isChatCapable,
          isTrue,
        );
        expect(
          result.data!
              .firstWhere((m) => m.id == 'text-embedding-3-small')
              .isChatCapable,
          isFalse,
          reason: 'embedding models must never be offered as the chat model',
        );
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

      test('custom at http localhost without a key lists local models (#1030)',
          () async {
        final client = _FakeHttpClient();
        client.handler = (request) async {
          expect(request.url.scheme, 'http');
          expect(request.url.host, 'localhost');
          expect(request.url.port, 1234);
          expect(request.headers.containsKey('Authorization'), isFalse);
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'local-model'},
              ],
            }),
            200,
          );
        };

        final service = ModelListingService(
          apiKey: '',
          baseUrl: 'http://localhost:1234/v1',
          httpClient: client,
          provider: LlmProvider.custom,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isSuccess, isTrue);
        expect(result.data![0].id, 'local-model');
      });
    });
  });

    group('malformed OpenRouter records (#1425)', () {
      test('skips a malformed record and keeps valid models', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
              jsonEncode({
                'data': [
                  null,
                  'not-a-record',
                  {'id': 'good-model', 'name': 'Good Model'},
                ],
              }),
              200,
            );

        final service = ModelListingService(apiKey: 'k', httpClient: client);
        final result = await service
            .fetchAvailableModels(provider: LlmProvider.openRouter);

        expect(result.isSuccess, isTrue);
        expect(result.data, hasLength(1));
        expect(result.data!.single.id, 'good-model');
      });

      test('fails when data is not a list', () async {
        final client = _FakeHttpClient();
        client.handler =
            (_) async => http.Response(jsonEncode({'data': 'oops'}), 200);

        final service = ModelListingService(apiKey: 'k', httpClient: client);
        final result = await service
            .fetchAvailableModels(provider: LlmProvider.openRouter);

        expect(result.isFailure, isTrue);
      });
    });

    group('http client lifecycle (#1421)', () {
      test('closes the client when the listing finishes', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(jsonEncode({'data': []}), 200);

        final service = ModelListingService(apiKey: 'k', httpClient: client);
        await service.fetchAvailableModels();

        expect(client.closeCount, 1);
      });

      test('closes the client when the request fails', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => throw Exception('boom');

        final service = ModelListingService(apiKey: 'k', httpClient: client);
        final result = await service.fetchAvailableModels();

        expect(result.isFailure, isTrue);
        expect(client.closeCount, 1);
      });

      test('dispose closes without a prior fetch (timeout path)', () {
        final client = _FakeHttpClient();
        final service = ModelListingService(apiKey: 'k', httpClient: client);

        service.dispose();

        expect(client.closeCount, 1);
      });

      test('dispose is idempotent', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(jsonEncode({'data': []}), 200);

        final service = ModelListingService(apiKey: 'k', httpClient: client);
        await service.fetchAvailableModels();
        service.dispose();
        service.dispose();

        expect(client.closeCount, 1);
      });
    });

    group('trailing-slash base URLs (#1426)', () {
      test('strips trailing slash before appending /models', () async {
        Uri? requestedUrl;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requestedUrl = request.url;
          return http.Response(jsonEncode({'data': [{'id': 'm'}]}), 200);
        };

        final service = ModelListingService(
          apiKey: 'k',
          baseUrl: 'https://gateway.example.com/v1/',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isSuccess, isTrue);
        expect(requestedUrl!.path, '/v1/models');
      });

      test('strips trailing slash for the Ollama tags endpoint', () async {
        Uri? requestedUrl;
        final client = _FakeHttpClient();
        client.handler = (request) async {
          requestedUrl = request.url;
          return http.Response(jsonEncode({'models': [{'name': 'm'}]}), 200);
        };

        final service = ModelListingService(
          apiKey: '',
          baseUrl: 'http://localhost:11434/',
          httpClient: client,
          provider: LlmProvider.ollama,
        );
        await service.fetchAvailableModels();

        expect(requestedUrl!.path, '/api/tags');
      });
    });

    group('custom provider label (#1427)', () {
      test('labels custom-endpoint models as Custom, not OpenAI', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
              jsonEncode({
                'data': [
                  {'id': 'gateway-model'},
                ],
              }),
              200,
            );

        final service = ModelListingService(
          apiKey: 'k',
          baseUrl: 'https://models.example',
          httpClient: client,
          provider: LlmProvider.custom,
        );
        final result = await service.fetchAvailableModels();

        expect(result.isSuccess, isTrue);
        expect(result.data!.single.provider, 'Custom');
      });

      test('keeps the OpenAI label for the OpenAI branch', () async {
        final client = _FakeHttpClient();
        client.handler = (_) async => http.Response(
              jsonEncode({
                'data': [
                  {'id': 'gpt-4o'},
                ],
              }),
              200,
            );

        final service = ModelListingService(
          apiKey: 'k',
          httpClient: client,
          provider: LlmProvider.openAI,
        );
        final result = await service.fetchAvailableModels();

        expect(result.data!.single.provider, 'OpenAI');
      });
    });

  group('registerCatalogPricing', () {
    tearDown(TokenPricingConfig.clearModelPricing);

    test('prices two catalog models differently for equal tokens', () {
      // The production path: the fetched listing teaches the single table
      // the usage meter reads; nothing here calls registerModelPricing.
      final cheap = AiModel.fromOpenRouter({
        'id': 'vendor/cheap',
        'pricing': {'prompt': '0.000001', 'completion': '0.000002'},
      });
      final flagship = AiModel.fromOpenRouter({
        'id': 'vendor/flagship',
        'pricing': {'prompt': '0.00001', 'completion': '0.00003'},
      });

      expect(registerCatalogPricing([cheap, flagship]), 2);

      final at = DateTime.utc(2026, 12, 21);
      final cheapCost = TokenPricingConfig.pricingFor('vendor/cheap', at)!
          .calculateTotalCost(1000, 500, 0);
      final flagshipCost = TokenPricingConfig.pricingFor('vendor/flagship', at)!
          .calculateTotalCost(1000, 500, 0);
      expect(flagshipCost, greaterThan(cheapCost));
    });

    test('skips models without a published price', () {
      final unpriced = AiModel(
        id: 'vendor/unpriced', name: 'Unpriced', provider: 'OpenRouter',
      );
      expect(registerCatalogPricing([unpriced]), 0);
      expect(
        TokenPricingConfig.pricingFor('vendor/unpriced', DateTime.utc(2026)),
        isNull,
      );
    });

    test('registers local Ollama models at the free rate (#2424)', () {
      final local = AiModel.fromOllama({'name': 'llama3.2:latest'});
      expect(registerCatalogPricing([local]), 1);
      final pricing =
          TokenPricingConfig.pricingFor('llama3.2:latest', DateTime.utc(2026));
      expect(pricing, isNotNull);
      expect(pricing!.calculateTotalCost(1000, 500, 0), 0.0);
    });

    test('skips sentinel (-1) listing prices (#2424)', () {
      final sentinel = AiModel.fromOpenRouter({
        'id': 'vendor/sentinel',
        'pricing': {'prompt': '-1', 'completion': '-1'},
      });
      expect(registerCatalogPricing([sentinel]), 0);
      expect(
        TokenPricingConfig.pricingFor('vendor/sentinel', DateTime.utc(2026)),
        isNull,
      );
    });

    test('a later listing overwrites the earlier price', () {
      final first = AiModel.fromOpenRouter({
        'id': 'vendor/m',
        'pricing': {'prompt': '0.000001', 'completion': '0.000001'},
      });
      final second = AiModel.fromOpenRouter({
        'id': 'vendor/m',
        'pricing': {'prompt': '0.000002', 'completion': '0.000002'},
      });
      registerCatalogPricing([first]);
      registerCatalogPricing([second]);
      expect(
        TokenPricingConfig.pricingFor('vendor/m', DateTime.utc(2026))!
            .inputCostPerToken,
        0.000002,
      );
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
              'output': {'price': 0.30},
            },
          },
        });
        expect(visionModel.id, 'deepseek-v4.1-flash');
        expect(visionModel.name, 'DeepSeek V4.1 Flash 1214');
        expect(visionModel.provider, 'OpenCode Go');
        expect(visionModel.contextLength, '1000000');
        expect(visionModel.pricing, isNotNull);
        expect(visionModel.pricing!.inputCostPerToken, closeTo(0.15 / 1000000, 1e-12));
        expect(visionModel.pricing!.outputCostPerToken, closeTo(0.30 / 1000000, 1e-12));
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
