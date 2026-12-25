import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/string_extensions.dart';

@HiveType(typeId: 12)
class Markscheme extends HiveObject {
  @HiveField(0)
  final String questionId;

  @HiveField(1)
  final String correctAnswer;

  @HiveField(2)
  final List<String> acceptableAnswers;

  @HiveField(3)
  final String? explanation;

  @HiveField(4)
  final double? markschemePoints;

  @HiveField(5, defaultValue: [])
  final List<MarkSchemeStep> steps;

  Markscheme({
    this.questionId = '',
    required this.correctAnswer,
    List<String>? acceptableAnswers,
    this.explanation,
    this.markschemePoints,
    List<MarkSchemeStep>? steps,
  })  : acceptableAnswers = acceptableAnswers ?? [],
        steps = steps ?? [];

  Map<String, dynamic> toJson() => {
    'questionId': questionId,
    'correctAnswer': correctAnswer,
    'acceptableAnswers': acceptableAnswers,
    'explanation': explanation,
    'markschemePoints': markschemePoints,
    'steps': steps.map((s) => s.toJson()).toList(),
  };

  factory Markscheme.fromJson(Map<String, dynamic> json) {
    final rawQuestionId = json['questionId'];
    final rawCorrectAnswer = json['correctAnswer'];
    final rawAcceptableAnswers = json['acceptableAnswers'];
    final rawExplanation = json['explanation'];
    final rawMarkschemePoints = json['markschemePoints'];
    final rawSteps = json['steps'];
    return Markscheme(
      questionId: rawQuestionId is String ? rawQuestionId : '',
      correctAnswer: rawCorrectAnswer is String ? rawCorrectAnswer : '',
      acceptableAnswers: rawAcceptableAnswers is List
          ? rawAcceptableAnswers.whereType<String>().toList()
          : [],
      explanation: rawExplanation is String ? rawExplanation : null,
      markschemePoints: rawMarkschemePoints is num
          ? rawMarkschemePoints.toDouble()
          : null,
      steps: rawSteps is List
          ? rawSteps
              .whereType<Map>()
              .map((s) => MarkSchemeStep.fromJson(
                  Map<String, dynamic>.from(s)))
              .toList()
          : [],
    );
  }

  /// Matches the answer against the correct answer and the explicit
  /// acceptable alternatives only. Free-text and step-based answers are
  /// graded by the LLM evaluator with manual review, never by substring
  /// containment here.
  bool isMatch(String userAnswer) {
    if (AnswerComparator.areEquivalent(userAnswer, correctAnswer)) {
      return true;
    }
    for (final acceptable in acceptableAnswers) {
      if (acceptable.normalized.isEmpty) continue;
      if (AnswerComparator.areEquivalent(userAnswer, acceptable)) {
        return true;
      }
    }
    return false;
  }

  Markscheme copyWith({
    String? questionId,
    String? correctAnswer,
    List<String>? acceptableAnswers,
    String? explanation,
    double? markschemePoints,
    List<MarkSchemeStep>? steps,
  }) {
    return Markscheme(
      questionId: questionId ?? this.questionId,
      correctAnswer: correctAnswer ?? this.correctAnswer,
      acceptableAnswers: acceptableAnswers ?? this.acceptableAnswers,
      explanation: explanation ?? this.explanation,
      markschemePoints: markschemePoints ?? this.markschemePoints,
      steps: steps ?? this.steps,
    );
  }
}

@HiveType(typeId: 13)
class MarkSchemeStep {
  @HiveField(0)
  final String stepNumber;

  @HiveField(1)
  final String requiredAnswer;

  @HiveField(2)
  final double points;

  @HiveField(3)
  final String? description;

  MarkSchemeStep({
    required this.stepNumber,
    required this.requiredAnswer,
    required this.points,
    this.description,
  });

  Map<String, dynamic> toJson() => {
    'stepNumber': stepNumber,
    'requiredAnswer': requiredAnswer,
    'points': points,
    'description': description,
  };

  factory MarkSchemeStep.fromJson(Map<String, dynamic> json) {
    final rawStepNumber = json['stepNumber'];
    final rawRequiredAnswer = json['requiredAnswer'];
    final rawPoints = json['points'];
    final rawDescription = json['description'];
    return MarkSchemeStep(
      stepNumber: rawStepNumber is String ? rawStepNumber : '',
      requiredAnswer: rawRequiredAnswer is String ? rawRequiredAnswer : '',
      points: rawPoints is num ? rawPoints.toDouble() : 1.0,
      description: rawDescription is String ? rawDescription : null,
    );
  }
}
