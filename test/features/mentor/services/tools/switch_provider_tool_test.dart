import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/mentor/services/tools/switch_provider_tool.dart';
void main() {
  group('SwitchProviderTool', () {
    late List<Map<String, dynamic>> receivedCalls;

    setUp(() {
      receivedCalls = [];
    });

    SwitchProviderTool buildTool({
      bool shouldSucceed = true,
    }) {
      return SwitchProviderTool(
        onSwitch: ({
          required LlmProvider provider,
          required String? apiKey,
          required String? baseUrl,
          required String? model,
        }) async {
          receivedCalls.add({
            'provider': provider,
            'apiKey': apiKey,
            'baseUrl': baseUrl,
            'model': model,
          });
          return shouldSucceed
              ? Result.success(null)
              : Result.failure('settings persistence failed');
        },
      );
    }

    /// Drives the enforced flow: propose, record the student tapping Confirm
    /// in the app UI, then confirm with the confirmed one-time token.
    Future<Map<String, dynamic>> proposeAndConfirm(
      SwitchProviderTool tool,
      Map<String, dynamic> args,
    ) async {
      final proposal = await tool.execute(args);
      expect(proposal['requiresConfirmation'], isTrue,
          reason: 'the first call must always ask the student to confirm');
      expect(proposal['success'], isFalse,
          reason: 'the first call must not report the switch as done');
      final token = proposal['confirmationToken'];
      expect(token, isA<String>());
      expect(tool.confirmProposal(token as String), isTrue,
          reason: 'a live proposal must be confirmable in the UI');
      return tool.execute({...args, 'confirmationToken': token});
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

    test('parameters include provider, apiKey, baseUrl, model, confirmationToken', () {
      final tool = buildTool();
      final params = tool.parameters;
      expect(params['type'], 'object');
      expect(params['properties'], containsPair('provider', isA<Map>()));
      expect(params['properties'], containsPair('apiKey', isA<Map>()));
      expect(params['properties'], containsPair('baseUrl', isA<Map>()));
      expect(params['properties'], containsPair('model', isA<Map>()));
      expect(params['properties'], containsPair('confirmationToken', isA<Map>()));
      expect(params['required'], contains('provider'));
      expect(params['required'], isNot(contains('apiKey')));
      expect(params['required'], isNot(contains('baseUrl')));
      expect(params['required'], isNot(contains('model')));
      expect(params['required'], isNot(contains('confirmationToken')));
    });

    test('first call only proposes — the configuration is untouched', () async {
      final tool = buildTool();

      final proposal = await tool.execute({
        'provider': 'ollama',
        'model': 'llama3',
      });

      expect(proposal['success'], isFalse);
      expect(proposal['requiresConfirmation'], isTrue);
      expect(proposal['confirmationToken'], isA<String>());
      expect(proposal['proposal'], isA<Map<String, dynamic>>());
      expect(receivedCalls, isEmpty,
          reason: 'no provider switch may happen before explicit confirmation');
    });

    test('a model-echoed token without UI confirmation switches nothing',
        () async {
      final tool = buildTool();

      final proposal = await tool.execute({
        'provider': 'ollama',
        'model': 'llama3',
      });
      final token = proposal['confirmationToken'] as String;

      // Same-turn self-confirmation: the model echoes the token back without
      // any student tap in the UI. Nothing may be switched.
      final echoed = await tool.execute({
        'provider': 'ollama',
        'model': 'llama3',
        'confirmationToken': token,
      });

      expect(echoed['success'], isFalse);
      expect(echoed['requiresConfirmation'], isTrue);
      expect(receivedCalls, isEmpty);

      // The refused proposal survives, so a later real UI confirmation plus
      // retry still switches exactly once.
      expect(tool.confirmProposal(token), isTrue);
      final confirmed = await tool.execute({
        'provider': 'ollama',
        'model': 'llama3',
        'confirmationToken': token,
      });
      expect(confirmed['success'], isTrue);
      expect(receivedCalls, hasLength(1));
    });

    test('confirmProposal returns false for an unknown token', () async {
      final tool = buildTool();
      expect(tool.confirmProposal('not-a-real-token'), isFalse);
    });

    test('calls onSwitch with ollama provider and model after confirmation', () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
        'provider': 'ollama',
        'model': 'llama3',
      });

      expect(result['success'], isTrue);
      expect(result['provider'], 'ollama');
      expect(result['model'], 'llama3');
      expect(result['apiKeySet'], isFalse);
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['provider'], LlmProvider.ollama);
      expect(receivedCalls.first['model'], 'llama3');
      expect(receivedCalls.first['apiKey'], isNull);
    });

    test('ollama does not require API key', () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
        'provider': 'ollama',
      });

      expect(result['success'], isTrue);
      expect(result['apiKeySet'], isFalse);
      expect(receivedCalls, hasLength(1));
    });

    test('openRouter requires API key', () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
        'provider': 'openRouter',
        'apiKey': 'sk-test-123',
        'model': 'gemini-2.0-flash',
      });

      expect(result['success'], isTrue);
      expect(result['apiKeySet'], isTrue);
      expect(receivedCalls.first['apiKey'], 'sk-test-123');
    });

    test('non-ollama provider without API key returns failure', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'provider': 'openAI',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('API key'));
      expect(receivedCalls, isEmpty,
          reason: 'Callback should not be invoked when validation fails');
    });

    test('custom provider requires API key', () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
        'provider': 'custom',
        'baseUrl': 'http://localhost:8080',
        'apiKey': 'sk-custom',
        'model': 'claude-3-haiku',
      });

      expect(result['success'], isTrue);
      expect(result['model'], 'claude-3-haiku');
      expect(receivedCalls.first['baseUrl'], 'http://localhost:8080');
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
      final result1 = await proposeAndConfirm(tool, {
        'provider': 'OpenRouter',
        'apiKey': 'sk-test',
      });
      expect(result1['success'], isTrue);
    });

    test('reports failure when onSwitch callback fails', () async {
      final tool = buildTool(shouldSucceed: false);

      final result = await proposeAndConfirm(tool, {
        'provider': 'ollama',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('settings persistence failed'));
      expect(receivedCalls, hasLength(1));
    });

    test('uses default model when none provided', () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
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

      final result = await proposeAndConfirm(tool, {
        'provider': 'openRouter',
        'apiKey': 'sk-test-123',
      });

      expect(result['success'], isTrue);
      expect(result['model'], 'gemini-2.0-flash');
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['model'], 'gemini-2.0-flash');
      expect(receivedCalls.first['model'], result['model'],
          reason: 'reported model and applied model must agree');
      expect(result['message'],
          contains('Switched to openRouter with model gemini-2.0-flash'));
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

    test('tool result never contains the raw API key', () async {
      final tool = buildTool();
      const rawKey = 'sk-live-secret-381';

      final result = await proposeAndConfirm(tool, {
        'provider': 'openRouter',
        'apiKey': rawKey,
        'model': 'gemini-2.0-flash',
      });

      expect(result['success'], isTrue);
      expect(result.containsKey('apiKey'), isFalse,
          reason: 'The result is echoed to the model and persisted to '
              'conversation memory, so it must never carry key material');
      expect(jsonEncode(result), isNot(contains(rawKey)));
      expect(result['apiKeySet'], isTrue);
      // The confirmed switch still applies the key via the secure callback.
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['apiKey'], rawKey);
    });
  });
}
