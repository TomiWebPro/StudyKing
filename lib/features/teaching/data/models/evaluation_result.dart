class EvaluationResult {
  final double score;
  final String explanation;
  final double? partialCredit;
  final Map<String, double>? conceptBreakdown;
  final String? correctAnswer;
  final List<String>? options;
  final String? exerciseType;

  const EvaluationResult({
    required this.score,
    required this.explanation,
    this.partialCredit,
    this.conceptBreakdown,
    this.correctAnswer,
    this.options,
    this.exerciseType,
  });

  Map<String, dynamic> toJson() => {
    'score': score,
    'explanation': explanation,
    if (partialCredit != null) 'partialCredit': partialCredit,
    if (conceptBreakdown != null) 'conceptBreakdown': conceptBreakdown,
    if (correctAnswer != null) 'correctAnswer': correctAnswer,
    if (options != null) 'options': options,
    if (exerciseType != null) 'exerciseType': exerciseType,
  };

  factory EvaluationResult.fromJson(Map<String, dynamic> json) {
    final optionsRaw = json['options'];
    List<String>? parsedOptions;
    if (optionsRaw is List) {
      parsedOptions = optionsRaw.cast<String>();
    }

    // A missing or non-numeric score is a parse failure, not a genuine
    // 0.5 partial grade: callers (ExerciseEvaluator) catch the
    // FormatException and report the answer as unevaluable instead of
    // recording a fabricated mastery attempt.
    final scoreRaw = json['score'];
    if (scoreRaw is! num || scoreRaw.isNaN || scoreRaw.isInfinite) {
      throw FormatException('EvaluationResult missing or invalid score', json);
    }
    // A score outside 0..1 is equally unusable (#2110): a model answering on
    // a 0-100 scale ("score": 85) or with a negative value used to be
    // accepted and decided correctness/mastery via the 0.7 threshold. The
    // FormatException makes the evaluator report it as unevaluable (and log
    // it) instead of recording a bogus mastery attempt.
    final score = scoreRaw.toDouble();
    if (score < 0 || score > 1) {
      throw FormatException(
        'EvaluationResult score $score is outside the valid 0..1 range',
        json,
      );
    }

    return EvaluationResult(
      score: score,
      explanation: json['explanation'] as String? ?? '',
      partialCredit: (json['partialCredit'] as num?)?.toDouble(),
      conceptBreakdown: json['conceptBreakdown'] != null
          ? Map<String, double>.from(
              (json['conceptBreakdown'] as Map).map(
                (k, v) => MapEntry(k as String, (v as num).toDouble()),
              ),
            )
          : null,
      correctAnswer: json['correctAnswer'] as String?,
      options: parsedOptions,
      exerciseType: (json['type'] as String?) ?? (json['exerciseType'] as String?),
    );
  }
}
