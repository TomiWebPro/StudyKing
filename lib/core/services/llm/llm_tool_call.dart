import 'dart:convert';

import '../../utils/secret_redaction.dart' show redactApiKeyValues;

/// A tool the model may call, declared on a request.
///
/// This is the transport-level declaration only: the provider receives a
/// name, a description and a JSON-schema [parameters] object. Executing the
/// tool stays in the agent loop.
class LlmToolDefinition {
  const LlmToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  /// OpenAI-compatible function schema.
  ///
  /// Ollama's `/api/chat` accepts the same object under `tools`, so both
  /// provider families share one encoding instead of drifting apart.
  Map<String, dynamic> toJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

/// One function call requested by the assistant.
///
/// [arguments] is the raw JSON string the provider returned; callers decode
/// it ([argumentsAsMap]) and validate the schema themselves, exactly like the
/// text protocol's `ARGUMENTS:` payload.
class LlmToolCall {
  const LlmToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });

  /// Provider-assigned call id, echoed back on the matching tool result.
  /// Empty when a provider (older Ollama) omits it.
  final String id;
  final String name;
  final String arguments;

  /// Decoded arguments, or null when the provider sent invalid JSON.
  Map<String, dynamic>? get argumentsAsMap {
    try {
      final decoded = jsonDecode(arguments);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Arguments safe to record or log.
  ///
  /// The `switch_provider` tool carries the new provider's key in its
  /// arguments: the executor needs the real value, but any recorded copy
  /// (task history, logs, follow-up prompts) must be masked with the same
  /// redaction the agent loop applies to the text protocol.
  String get recordedArguments => redactApiKeyValues(arguments);

  /// Assistant turn that replays this call into the conversation.
  Map<String, dynamic> toAssistantMessageJson() => {
    'role': 'assistant',
    'content': null,
    'tool_calls': [
      {
        'id': id,
        'type': 'function',
        'function': {'name': name, 'arguments': arguments},
      },
    ],
  };

  /// Tool-result turn bound to the originating call id.
  static Map<String, dynamic> toolResultMessage({
    required String toolCallId,
    required String content,
  }) => {'role': 'tool', 'tool_call_id': toolCallId, 'content': content};

  /// Reads one `tool_calls[]` entry, or null when it is malformed.
  static LlmToolCall? tryParse(Object? json) {
    if (json is! Map) return null;
    final function = json['function'];
    if (function is! Map) return null;
    final name = function['name'];
    if (name is! String || name.isEmpty) return null;
    final rawArguments = function['arguments'];
    final arguments = switch (rawArguments) {
      String value => value,
      null => '',
      _ => jsonEncode(rawArguments),
    };
    final id = json['id'];
    return LlmToolCall(
      id: id is String ? id : '',
      name: name,
      arguments: arguments,
    );
  }
}

/// A non-streaming provider reply: assistant text and/or requested tool
/// calls.
///
/// A pure tool-call reply has no [content] but is still a successful
/// completion - the model asked to act, it did not fail.
class LlmChatCompletion {
  const LlmChatCompletion({this.content, this.toolCalls = const []});

  final String? content;
  final List<LlmToolCall> toolCalls;

  bool get hasToolCalls => toolCalls.isNotEmpty;

  /// True when the provider returned neither text nor a tool call.
  bool get isEmpty => (content == null || content!.isEmpty) && toolCalls.isEmpty;
}
