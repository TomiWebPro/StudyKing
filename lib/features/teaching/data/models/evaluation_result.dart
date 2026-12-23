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
      // Validate element-wise: cast<String>() is lazy, so a non-string
      // element would only throw later, outside the caller's try/catch.
      parsedOptions = optionsRaw.whereType<String>().toList();
    }

    Map<String, double>? parsedBreakdown;
    final breakdownRaw = json['conceptBreakdown'];
    if (breakdownRaw != null) {
      if (breakdownRaw is Map) {
        final valid = <String, double>{};
        var dropped = 0;
        for (final entry in breakdownRaw.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is String && value is num) {
            valid[key] = value.toDouble();
          } else {
            dropped++;
          }
        }
        if (dropped > 0) {
          _logger.w(
            'Dropped $dropped malformed conceptBreakdown entries',
          );
        }
        parsedBreakdown = valid.isEmpty ? null : valid;
      } else {
        _logger.w(
          'Malformed conceptBreakdown shape: ${breakdownRaw.runtimeType}',
        );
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

    final typeRaw = json['type'];
    final exerciseTypeRaw = json['exerciseType'];
    final explanationRaw = json['explanation'];
    final partialRaw = json['partialCredit'];
    final correctAnswerRaw = json['correctAnswer'];

    return EvaluationResult(
      score: score,
      explanation: explanationRaw is String ? explanationRaw : '',
      partialCredit: partialRaw is num ? partialRaw.toDouble() : null,
      conceptBreakdown: parsedBreakdown,
      correctAnswer: correctAnswerRaw is String ? correctAnswerRaw : null,
      options: parsedOptions,
      exerciseType: typeRaw is String
          ? typeRaw
          : (exerciseTypeRaw is String ? exerciseTypeRaw : null),
    );
  }
}
