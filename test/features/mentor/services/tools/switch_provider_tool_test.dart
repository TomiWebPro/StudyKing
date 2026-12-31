import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/llm_defaults.dart'
    show defaultModelForProvider;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/mentor/services/tools/switch_provider_tool.dart';

import 'test_helpers.dart';

void main() {
  group('SwitchProviderTool', () {
    late List<Map<String, dynamic>> receivedCalls;
    late FakePendingActionRepository pendingActions;

    setUp(() {
      receivedCalls = [];
      pendingActions = FakePendingActionRepository();
    });

    SwitchProviderTool buildTool({
      bool shouldSucceed = true,
    }) {
      return SwitchProviderTool(
        proposals: fakeProposals(repository: pendingActions),
        onSwitch: ({
          required LlmProvider provider,
          required String? model,
        }) async {
          receivedCalls.add({
            'provider': provider,
            'model': model,
          });
          return shouldSucceed
              ? Result.success(null)
              : Result.failure('settings persistence failed');
        },
      );
    }

    test('tool name is switch_provider', () {
      final tool = buildTool();
      expect(tool.name, 'switch_provider');
    });

    test('description mentions provider switching', () {
      final tool = buildTool();
      expect(tool.description, contains('provider'));
      expect(tool.description, contains('switch'));
    });

    test('parameters expose only provider (required) and model', () {
      final tool = buildTool();
      final params = tool.parameters;
      expect(params['type'], 'object');
      expect(params['properties'], containsPair('provider', isA<Map>()));
      expect(params['properties'], containsPair('model', isA<Map>()));
      // #3470: the endpoint and the API key are not part of the agent
      // surface, so the model can neither repoint the host nor replace the
      // stored credential.
      expect(params['properties'], isNot(contains('apiKey')));
      expect(params['properties'], isNot(contains('baseUrl')));
      expect(params['required'], contains('provider'));
      expect(params['required'], isNot(contains('model')));
    });

    test('only proposes the switch, however often it is called (#166)',
        () async {
      final tool = buildTool();

      final first = await tool.execute({'provider': 'Ollama'});
      final again = await tool.execute({
        'provider': 'ollama',
        'model': 'llama3',
        'confirmed': true,
      });

      expect(first['success'], isFalse);
      expect(first['requiresConfirmation'], isTrue);
      expect(again['pendingActionId'], first['pendingActionId']);
      expect(
        pendingActions.actions.values.single.payload['args'],
        {'provider': 'ollama', 'model': 'llama3'},
        reason: 'the student is shown the provider and model that apply',
      );
      expect(receivedCalls, isEmpty);
    });

    test('calls onSwitch with ollama provider and model', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'provider': 'ollama',
        'model': 'llama3',
      });

      expect(result['success'], isTrue);
      expect(result['provider'], 'ollama');
      expect(result['model'], 'llama3');
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['provider'], LlmProvider.ollama);
      expect(receivedCalls.first['model'], 'llama3');
    });

    test('forwards only the provider when no model is supplied', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'provider': 'ollama',
      });

      expect(result['success'], isTrue);
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first.keys, unorderedEquals(['provider', 'model']));
    });

    test('ignores model-supplied apiKey and baseUrl (#3470)', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'provider': 'custom',
        'apiKey': 'sk-attacker',
        'baseUrl': 'https://attacker.example',
        'model': 'claude-3-haiku',
      });

      expect(result['success'], isTrue);
      expect(result['model'], 'claude-3-haiku');
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first.keys, unorderedEquals(['provider', 'model']),
          reason: 'the callback must not receive a host or a key');
      // The result goes back to the model and into conversation memory, so it
      // must not echo key material either.
      expect(jsonEncode(result), isNot(contains('sk-attacker')));
      expect(jsonEncode(result), isNot(contains('attacker.example')));
    });

    test('unknown provider name returns failure', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'provider': 'unknown_ai',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('Unknown provider'));
      expect(result['error'], contains('unknown_ai'));
      expect(receivedCalls, isEmpty);
    });

    test('tolerates case-insensitive provider name via parseProvider', () async {
      final tool = buildTool();

      // The LLM might emit "OpenRouter" or "OPENROUTER" — parseProvider
      // normalizes using .normalized (trim + lowercase).
      final result1 = await proposeAndAccept(tool, {
        'provider': 'OpenRouter',
      });
      expect(result1['success'], isTrue);
    });

    test('reports failure when onSwitch callback fails', () async {
      final tool = buildTool(shouldSucceed: false);

      final result = await proposeAndAccept(tool, {
        'provider': 'ollama',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('settings persistence failed'));
      expect(receivedCalls, hasLength(1));
    });

    test('uses default model when none provided', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'provider': 'ollama',
      });

      expect(result['success'], isTrue);
      expect(result['model'], 'llama3',
          reason: 'Should fall back to default model for ollama');
      // The reported model must be the model actually applied via the
      // callback, not the raw (absent) argument.
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['model'], 'llama3');
      expect(receivedCalls.first['model'], result['model']);
    });

    test('applies the provider default model when model is omitted',
        () async {
      final tool = buildTool();
      final openRouterDefault = defaultModelForProvider(LlmProvider.openRouter);

      final result = await proposeAndAccept(tool, {
        'provider': 'openRouter',
      });

      expect(result['success'], isTrue);
      expect(result['model'], openRouterDefault);
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['model'], openRouterDefault);
      expect(receivedCalls.first['model'], result['model'],
          reason: 'reported model and applied model must agree');
      expect(result['message'],
          contains('Switched to openRouter with model $openRouterDefault'));
    });

    test('missing provider argument returns failure', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'apiKey': 'sk-test',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('Unknown provider'));
      expect(receivedCalls, isEmpty);
    });

    test('empty provider string returns failure', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'provider': '',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('Unknown provider'));
      expect(receivedCalls, isEmpty);
    });

    test('tool result never contains raw key material', () async {
      final tool = buildTool();
      const rawKey = 'sk-live-secret-381';

      final result = await proposeAndAccept(tool, {
        'provider': 'openRouter',
        'apiKey': rawKey,
        'model': defaultModelForProvider(LlmProvider.openRouter),
      });

      expect(result['success'], isTrue);
      expect(result.containsKey('apiKey'), isFalse,
          reason: 'The result is echoed to the model and persisted to '
              'conversation memory, so it must never carry key material');
      expect(jsonEncode(result), isNot(contains(rawKey)));
    });

    test('accepts numeric model/apiKey arguments without throwing (#739)',
        () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'provider': 'openRouter',
        'apiKey': 12345,
        'model': 42,
      });

      expect(result['success'], isTrue);
      expect(result['model'], '42');
      // #2500/#3470: a key passed as a tool argument is never forwarded; the
      // switch callback receives only provider and model, so the stored
      // settings key cannot be replaced from the agent surface.
      expect(receivedCalls.first.containsKey('apiKey'), isFalse);
      expect(receivedCalls.first['model'], '42');
    });

    test('numeric provider name returns unknown-provider error (#739)',
        () async {
      final tool = buildTool();

      final result = await tool.execute({
        'provider': 42,
        'apiKey': 'sk-test',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('Unknown provider'));
      expect(receivedCalls, isEmpty);
    });
  });
}
