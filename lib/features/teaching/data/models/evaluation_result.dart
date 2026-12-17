import 'package:studyking/core/utils/logger.dart';

class EvaluationResult {
  static final Logger _logger = const Logger('EvaluationResult');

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

    // #2110: every consumer (correctness thresholds, mastery attempts,
    // pacing) assumes a 0..1 score. An LLM answering on a 0-100 scale
    // ("score": 85) used to be accepted verbatim and counted as correct.
    // Normalize that unambiguous percentage scale with a warning, and
    // reject anything else so an out-of-range value is never a grade.
    final rawScore = scoreRaw.toDouble();
    var score = rawScore;
    if (rawScore < 0 || rawScore > 1) {
      if (rawScore > 1 && rawScore <= 100) {
        score = rawScore / 100;
        _logger.w(
          'Normalized out-of-range evaluation score $rawScore to $score',
        );
      } else {
        _logger.w('Rejected evaluation score outside 0..100: $rawScore');
        throw FormatException('EvaluationResult score outside 0..100', json);
      }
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
