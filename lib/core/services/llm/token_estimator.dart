/// Shared token estimation for every LLM path that declares or records a
/// token count (issue #2594).
///
/// Historically each feature re-derived its own estimate: hard-coded
/// constants in the prep tools, a fixed 10k/2k reservation for every bulk
/// file, and `length ~/ 4` heuristics in the chat service. The prep-budget
/// gate then compared numbers that were never computed the same way.
/// [TokenEstimator] is the single source: characters -> chunk count -> the
/// per-stage call/token table below, so the gate, the prep tools, bulk
/// ingestion and chat-side accounting all agree.
class TokenEstimator {
  static const int charsPerToken = 4;

  /// Characters per ingestion chunk. Mirrors
  /// `ChunkedContentProcessor.maxCharsPerChunk` (core cannot import a
  /// feature); a drift here only changes the estimate, never the processing.
  static const int chunkChars = 3000;

  /// Prompt scaffolding (system prompt, topic list, JSON instructions) per
  /// LLM call beyond the chunk text itself.
  static const int promptOverheadTokens = 500;

  /// Per-chunk output sizes of the ingestion stages.
  static const int classifyOutputTokens = 60;
  static const int summarizeOutputTokensPerChunk = 400;
  static const int consolidateOutputTokens = 600;

  /// Questions per chunk cap (mirrors
  /// `ChunkedContentProcessor.maxQuestionsPerChunk`) and the tokens one
  /// generated question costs on the way out.
  static const int maxQuestionsPerChunk = 8;
  static const int tokensPerQuestion = 100;

  /// Lesson pre-generation output: the lesson blocks it writes.
  static const int lessonOutputTokens = 3000;

  /// Output tokens one generated question variant costs.
  static const int variantOutputTokens = 400;

  /// Representative source size used when a caller has nothing to measure
  /// at enqueue time (agent tools receive their arguments only when they
  /// execute).
  static const int defaultSourceChars = 30000;

  /// Rough token count for [chars] characters of text: four characters per
  /// token, rounded up so a non-empty text never estimates as zero.
  static int estimateChars(int chars) =>
      chars <= 0 ? 0 : (chars + charsPerToken - 1) ~/ charsPerToken;

  /// Rough token count of [text] - the single chat-side estimate.
  static int estimateTokens(String? text) => estimateChars(text?.length ?? 0);

  /// Number of chunks the ingestion pipeline splits [sourceChars]
  /// characters of text into.
  static int chunkCountFor(int sourceChars) =>
      sourceChars <= 0 ? 0 : (sourceChars + chunkChars - 1) ~/ chunkChars;

  /// Worst-case estimate for one full ingestion run over [sourceChars]
  /// characters of extracted text.
  ///
  /// The table assumes every chunk is a full [chunkChars] prompt, so it is an
  /// upper bound. Retries are deliberately not multiplied in: the chunked
  /// processor retries a call before counting it failed, and reserving the
  /// full 4x worst case would make any large source permanently exceed the
  /// category cap.
  static TokenEstimate ingestion(
    int sourceChars, {
    bool classify = true,
    bool summarize = true,
    bool generateQuestions = false,
  }) {
    final chunks = chunkCountFor(sourceChars);
    if (chunks == 0) return TokenEstimate.zero;
    final chunkTokens = estimateChars(chunkChars);
    var estimate = TokenEstimate.zero;
    if (classify) {
      estimate += TokenEstimate(
        calls: chunks,
        inputTokens: chunks * (chunkTokens + promptOverheadTokens),
        outputTokens: chunks * classifyOutputTokens,
      );
    }
    if (summarize) {
      final perChunkOutput = chunks * summarizeOutputTokensPerChunk;
      estimate += TokenEstimate(
        calls: chunks + 1, // per chunk + one consolidation call
        inputTokens: chunks * (chunkTokens + promptOverheadTokens) +
            perChunkOutput +
            promptOverheadTokens,
        outputTokens: perChunkOutput + consolidateOutputTokens,
      );
    }
    if (generateQuestions) {
      estimate += TokenEstimate(
        calls: chunks,
        inputTokens: chunks * (chunkTokens + promptOverheadTokens),
        outputTokens: chunks * maxQuestionsPerChunk * tokensPerQuestion,
      );
    }
    return estimate;
  }

  /// One knowledge-base parse call over [sourceChars] characters
  /// (`IngestPdfToKbTool`): the document text goes in and the structured
  /// chunk JSON comes back.
  static TokenEstimate knowledgeBaseParse(int sourceChars) {
    if (sourceChars <= 0) return TokenEstimate.zero;
    final sourceTokens = estimateChars(sourceChars);
    return TokenEstimate(
      inputTokens: sourceTokens + promptOverheadTokens,
      outputTokens: sourceTokens,
    );
  }

  /// Lesson pre-generation over [sourceChars] characters of topic material.
  static TokenEstimate lessonGeneration({
    int sourceChars = defaultSourceChars,
  }) {
    if (sourceChars <= 0) return TokenEstimate.zero;
    return TokenEstimate(
      inputTokens: estimateChars(sourceChars) + 2 * promptOverheadTokens,
      outputTokens: lessonOutputTokens,
    );
  }

  /// Question-variant generation producing [count] variants from a question
  /// of [questionChars] characters.
  static TokenEstimate questionVariants({
    int count = 3,
    int questionChars = 500,
  }) {
    if (count <= 0) return TokenEstimate.zero;
    return TokenEstimate(
      inputTokens: estimateChars(questionChars) + promptOverheadTokens,
      outputTokens: count * variantOutputTokens,
    );
  }

  /// Mastery refresh reads existing data and makes no LLM call, so it
  /// reserves nothing.
  static TokenEstimate masteryRefresh() => TokenEstimate.zero;
}

/// One token estimate: how many LLM calls the work performs and what they
/// are expected to consume.
class TokenEstimate {
  final int calls;
  final int inputTokens;
  final int outputTokens;

  const TokenEstimate({
    this.calls = 1,
    required this.inputTokens,
    required this.outputTokens,
  });

  static const TokenEstimate zero =
      TokenEstimate(calls: 0, inputTokens: 0, outputTokens: 0);

  int get totalTokens => inputTokens + outputTokens;

  TokenEstimate operator +(TokenEstimate other) => TokenEstimate(
        calls: calls + other.calls,
        inputTokens: inputTokens + other.inputTokens,
        outputTokens: outputTokens + other.outputTokens,
      );

  @override
  String toString() =>
      'TokenEstimate(calls: $calls, input: $inputTokens, output: $outputTokens)';
}
