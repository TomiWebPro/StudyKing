import 'dart:convert';

/// Estimated token cost of one operation (an LLM call or a prep-tool
/// invocation), priced by [TokenEstimator].
class TokenEstimate {
  /// Estimated prompt/input tokens.
  final int input;

  /// Estimated completion/output tokens.
  final int output;

  const TokenEstimate({required this.input, required this.output});

  /// Zero estimate (save-only / no-LLM work reserves nothing).
  static const TokenEstimate zero = TokenEstimate(input: 0, output: 0);

  TokenEstimate operator +(TokenEstimate other) => TokenEstimate(
        input: input + other.input,
        output: output + other.output,
      );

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

  /// Characters per ingestion chunk. Mirrors the chunked processor's
  /// per-chunk cap; a drift here only changes the estimate, never the
  /// processing.
  static const int chunkChars = 3000;

  /// Prompt scaffolding (system prompt, instructions) per LLM call beyond
  /// the chunk text itself.
  static const int promptOverheadTokens = 500;

  /// Per-chunk output sizes of the ingestion stages.
  static const int classifyOutputTokens = 60;
  static const int summarizeOutputTokensPerChunk = 400;
  static const int consolidateOutputTokens = 600;

  /// Questions per chunk cap and the tokens one generated question costs.
  static const int maxQuestionsPerChunk = 8;
  static const int tokensPerQuestion = 100;

  /// Representative source size when a caller has nothing to measure at
  /// enqueue time.
  static const int defaultSourceChars = 30000;

  /// Worst-case estimate for one full ingestion run over [sourceChars]
  /// characters (#2594): characters -> chunk count -> per-stage table, so
  /// the prep-budget gate, bulk ingestion and chat-side accounting agree.
  /// Retries are deliberately not multiplied in.
  static TokenEstimate ingestion(
    int sourceChars, {
    bool classify = true,
    bool summarize = true,
    bool generateQuestions = false,
  }) {
    if (sourceChars <= 0) return TokenEstimate.zero;
    final chunks = (sourceChars + chunkChars - 1) ~/ chunkChars;
    final chunkTokens = chunkChars ~/ charsPerToken;
    var estimate = TokenEstimate.zero;
    if (classify) {
      estimate = estimate +
          TokenEstimate(
            input: chunks * (chunkTokens + promptOverheadTokens),
            output: chunks * classifyOutputTokens,
          );
    }
    if (summarize) {
      final perChunkOutput = chunks * summarizeOutputTokensPerChunk;
      estimate = estimate +
          TokenEstimate(
            input: chunks * (chunkTokens + promptOverheadTokens) +
                perChunkOutput +
                promptOverheadTokens,
            output: perChunkOutput + consolidateOutputTokens,
          );
    }
    if (generateQuestions) {
      estimate = estimate +
          TokenEstimate(
            input: chunks * (chunkTokens + promptOverheadTokens),
            output: chunks * maxQuestionsPerChunk * tokensPerQuestion,
          );
    }
    return estimate;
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
