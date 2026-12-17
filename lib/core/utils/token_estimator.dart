import 'dart:convert';

/// Estimated token cost of one operation (an LLM call or a prep-tool
/// invocation), priced by [TokenEstimator].
class TokenEstimate {
  /// Estimated prompt/input tokens.
  final int input;

  /// Estimated completion/output tokens.
  final int output;

  const TokenEstimate({required this.input, required this.output});

  /// Total estimated tokens.
  int get total => input + output;

  @override
  String toString() => 'TokenEstimate(input: $input, output: $output)';

  @override
  bool operator ==(Object other) =>
      other is TokenEstimate && other.input == input && other.output == output;

  @override
  int get hashCode => Object.hash(input, output);
}

/// The app's single source of token estimation.
///
/// Every pre-call estimate - chat metering in `LlmChatService`, prep-tool
/// budget reservations, idle-executor stamps - is priced here from the
/// payload that will actually be sent. Features must not re-invent
/// `length ~/ 4` or carry their own per-feature token constants: they
/// describe their payload and ask this class for the price.
class TokenEstimator {
  TokenEstimator._();

  /// Characters per token used for text and JSON payloads.
  static const int charsPerToken = 4;

  /// Fixed per-image charge: base64 image bytes are never counted by
  /// characters, which would grossly overstate image turns (#897).
  static const int imagePartTokenEstimate = 85;

  /// Estimated tokens for [text].
  static int estimateText(String text) => text.length ~/ charsPerToken;

  /// Estimated tokens for any JSON-encodable payload (tool arguments,
  /// schemas, model responses).
  static int estimateJson(Object? payload) => estimateText(jsonEncode(payload));

  /// Estimated input tokens for an LLM message payload: every message's
  /// text content plus [imagePartTokenEstimate] per image part (OpenAI-style
  /// content parts and Ollama inline images).
  static int estimateMessages(List<Map<String, dynamic>> messages) {
    var chars = 0;
    var imageTokens = 0;
    for (final entry in messages) {
      final content = entry['content'];
      if (content is String) {
        chars += content.length;
      } else if (content is List) {
        for (final part in content) {
          if (part is Map) {
            final type = part['type'];
            if (type == 'text') {
              chars += (part['text'] as String? ?? '').length;
            } else if (type == 'image_url' || type == 'image') {
              imageTokens += imagePartTokenEstimate;
            }
          }
        }
      }
      // Ollama carries inline images under a separate `images` array on
      // the message rather than as content parts.
      final images = entry['images'];
      if (images is List) {
        imageTokens += images.length * imagePartTokenEstimate;
      }
    }
    return chars ~/ charsPerToken + imageTokens;
  }

  /// Estimated input tokens for one chat call: the full message payload
  /// when the caller built one (history included), otherwise the system
  /// prompt plus the newest message.
  static int estimateChatInput({
    required String message,
    required String systemPrompt,
    List<Map<String, dynamic>>? messages,
  }) {
    if (messages == null || messages.isEmpty) {
      return estimateText('$systemPrompt$message');
    }
    return estimateMessages(messages);
  }

  /// Prices one operation from its input and output payloads.
  ///
  /// When [output] is omitted the completion is priced at the input size:
  /// one shared answer-shape rule (a generation answers at the size of the
  /// material it was given) instead of a per-feature output constant.
  static TokenEstimate estimateCall({Object? input, Object? output}) {
    final inputTokens = estimateJson(input);
    return TokenEstimate(
      input: inputTokens,
      output: output == null ? inputTokens : estimateJson(output),
    );
  }
}
