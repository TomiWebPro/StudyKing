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

/// The single source of token estimation for prep work.
///
/// Prep-tool budget reservations, deferred-task stamps and task accounting
/// are all priced here from the payload that will actually be sent, so the
/// same invocation is never charged two different ways. Features must not
/// re-invent `length ~/ 4` or carry their own per-feature token constants:
/// they describe their payload and ask this class for the price.
class TokenEstimator {
  /// Characters per token used for text and JSON payloads.
  static const int charsPerToken = 4;

  /// Estimated tokens for [text].
  static int estimateText(String text) => text.length ~/ charsPerToken;

  /// Estimated tokens for any JSON-encodable payload (tool arguments,
  /// schemas, model responses).
  static int estimateJson(Object? payload) => estimateText(jsonEncode(payload));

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
