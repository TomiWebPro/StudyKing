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
      // Validate eagerly: a lazy cast would throw TypeError only when the
      // list is first iterated, outside the caller's FormatException handler.
      parsedOptions = <String>[];
      for (final option in optionsRaw) {
        if (option is! String) {
          throw FormatException(
            'EvaluationResult options must be strings',
            json,
          );
        }
        parsedOptions.add(option);
      }
    }

    final conceptBreakdownRaw = json['conceptBreakdown'];
    Map<String, double>? parsedConceptBreakdown;
    if (conceptBreakdownRaw != null) {
      if (conceptBreakdownRaw is! Map) {
        throw FormatException(
          'EvaluationResult conceptBreakdown must be a map',
          json,
        );
      }
      parsedConceptBreakdown = <String, double>{};
      for (final entry in conceptBreakdownRaw.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || value is! num) {
          throw FormatException(
            'EvaluationResult conceptBreakdown entries must be String -> num',
            json,
          );
        }
        parsedConceptBreakdown[key] = value.toDouble();
      }
    }

    // A missing or non-numeric score is a parse failure, not a genuine
    // 0.5 partial grade: callers (ExerciseEvaluator) catch the
    // FormatException and report the answer as unevaluable instead of
    // recording a fabricated mastery attempt.
    final scoreRaw = json['score'];
    if (scoreRaw is! num || scoreRaw.isNaN || scoreRaw.isInfinite) {
      throw FormatException('EvaluationResult missing or invalid score', json);
    }

    return EvaluationResult(
      score: scoreRaw.toDouble(),
      explanation: json['explanation'] as String? ?? '',
      partialCredit: (json['partialCredit'] as num?)?.toDouble(),
      conceptBreakdown: parsedConceptBreakdown,
      correctAnswer: json['correctAnswer'] as String?,
      options: parsedOptions,
      exerciseType: (json['type'] as String?) ?? (json['exerciseType'] as String?),
    );
  }
}
