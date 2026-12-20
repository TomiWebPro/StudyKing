import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm/llm_tool_call.dart';
import 'package:studyking/core/utils/secret_redaction.dart'
    show redactedApiKeyValue;

void main() {
  group('LlmToolDefinition', () {
    test('encodes the OpenAI function schema shared by both providers', () {
      const tool = LlmToolDefinition(
        name: 'read_source_content',
        description: 'Read the text of an ingested source',
        parameters: {
          'type': 'object',
          'properties': {
            'sourceId': {'type': 'string'},
          },
          'required': ['sourceId'],
        },
      );

      expect(tool.toJson(), {
        'type': 'function',
        'function': {
          'name': 'read_source_content',
          'description': 'Read the text of an ingested source',
          'parameters': {
            'type': 'object',
            'properties': {
              'sourceId': {'type': 'string'},
            },
            'required': ['sourceId'],
          },
        },
      });
    });
  });

  group('LlmToolCall', () {
    test('reads id, name and raw arguments from an OpenAI entry', () {
      final call = LlmToolCall.tryParse({
        'id': 'call_1',
        'type': 'function',
        'function': {
          'name': 'read_source_content',
          'arguments': '{"sourceId":"s1"}',
        },
      });

      expect(call, isNotNull);
      expect(call!.id, 'call_1');
      expect(call.name, 'read_source_content');
      expect(call.arguments, '{"sourceId":"s1"}');
      expect(call.argumentsAsMap, {'sourceId': 's1'});
    });

    test('keeps a call that has no id (older Ollama)', () {
      final call = LlmToolCall.tryParse({
        'function': {
          'name': 'set_plan',
          'arguments': '{"goal":"x"}',
        },
      });

      expect(call, isNotNull);
      expect(call!.id, isEmpty);
      expect(call.name, 'set_plan');
    });

    test('re-encodes non-string arguments instead of dropping them', () {
      final call = LlmToolCall.tryParse({
        'id': 'c1',
        'function': {
          'name': 'f',
          'arguments': {'a': 1},
        },
      });

      expect(call, isNotNull);
      expect(call!.argumentsAsMap, {'a': 1});
    });

    test('rejects entries without a usable function name', () {
      expect(LlmToolCall.tryParse(null), isNull);
      expect(LlmToolCall.tryParse('nope'), isNull);
      expect(LlmToolCall.tryParse({'id': 'c1'}), isNull);
      expect(
        LlmToolCall.tryParse({
          'function': {'name': '', 'arguments': '{}'},
        }),
        isNull,
      );
    });

    test('argumentsAsMap tolerates malformed JSON', () {
      const call = LlmToolCall(id: 'c1', name: 'f', arguments: '{not json');
      expect(call.argumentsAsMap, isNull);
    });

    test('recordedArguments masks API keys while arguments stay intact', () {
      const call = LlmToolCall(
        id: 'c1',
        name: 'switch_provider',
        arguments: '{"provider":"openai","apiKey":"sk-live-secret"}',
      );

      // The executor needs the real value...
      expect(call.argumentsAsMap!['apiKey'], 'sk-live-secret');
      // ...but any recorded copy must be masked, like the agent loop does
      // for the text protocol.
      final recorded = call.recordedArguments;
      expect(recorded, isNot(contains('sk-live-secret')));
      expect(recorded, contains(redactedApiKeyValue));
    });

    test('assistant replay and tool result round-trip the call id', () {
      const call = LlmToolCall(
        id: 'call_9',
        name: 'schedule_lesson',
        arguments: '{"subjectId":"s1"}',
      );

      expect(call.toAssistantMessageJson(), {
        'role': 'assistant',
        'content': null,
        'tool_calls': [
          {
            'id': 'call_9',
            'type': 'function',
            'function': {
              'name': 'schedule_lesson',
              'arguments': '{"subjectId":"s1"}',
            },
          },
        ],
      });
      expect(
        LlmToolCall.toolResultMessage(toolCallId: 'call_9', content: 'done'),
        {'role': 'tool', 'tool_call_id': 'call_9', 'content': 'done'},
      );
    });
  });

  group('LlmChatCompletion', () {
    test('a pure tool-call reply is a completion, not an empty answer', () {
      const completion = LlmChatCompletion(
        toolCalls: [LlmToolCall(id: 'c1', name: 'f', arguments: '{}')],
      );

      expect(completion.hasToolCalls, isTrue);
      expect(completion.isEmpty, isFalse);
      expect(completion.content, isNull);
    });

    test('text-only and blank replies', () {
      expect(const LlmChatCompletion(content: 'hi').isEmpty, isFalse);
      expect(const LlmChatCompletion().isEmpty, isTrue);
      expect(const LlmChatCompletion(content: '').isEmpty, isTrue);
    });
  });
}
