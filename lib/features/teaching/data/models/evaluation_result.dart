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

    final scoreRaw = json['score'];
    final partialRaw = json['partialCredit'];
    final explanationRaw = json['explanation'];
    final correctAnswerRaw = json['correctAnswer'];
    final typeRaw = json['type'];
    final exerciseTypeRaw = json['exerciseType'];

    return EvaluationResult(
      score: scoreRaw is num ? scoreRaw.toDouble() : 0.5,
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
