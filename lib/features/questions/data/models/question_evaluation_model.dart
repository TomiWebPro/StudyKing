import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/string_extensions.dart';

enum EvaluationType {
  exactMatch,
  acceptableMatch,
  fuzzyMatch,
  partialMatch,
  stepBased,
}

@HiveType(typeId: 14)
class QuestionEvaluation extends HiveObject {
  @HiveField(0)
  final String questionId;

  @HiveField(1)
  final String correctAnswer;

  @HiveField(2)
  final List<String> acceptableAnswers;

  @HiveField(3)
  final EvaluationType evaluationType;

  @HiveField(4)
  final String? explanation;

  @HiveField(5)
  final List<EvaluationStep>? steps;

  @HiveField(6)
  final double? maxPoints;

  @HiveField(7)
  final Map<String, dynamic>? metadata;

  @HiveField(8)
  final int version;

  QuestionEvaluation({
    required this.questionId,
    required this.correctAnswer,
    this.acceptableAnswers = const [],
    this.evaluationType = EvaluationType.exactMatch,
    this.explanation,
    this.steps,
    this.maxPoints,
    this.metadata,
    this.version = 1,
  });

  Map<String, dynamic> toJson() => {
    'questionId': questionId,
    'correctAnswer': correctAnswer,
    'acceptableAnswers': acceptableAnswers,
    'evaluationType': evaluationType.index,
    'explanation': explanation,
    'steps': steps?.map((s) => s.toJson()).toList(),
    'maxPoints': maxPoints,
    'metadata': metadata,
    'version': version,
  };

  /// Lenient restore parsing, mirroring `Question.fromJson`: every field is
  /// type- and range-checked with a safe fallback so one malformed record in
  /// a backup (out-of-range/string enum index, null ids, mistyped numbers)
  /// degrades to defaults instead of throwing and aborting the whole restore.
  factory QuestionEvaluation.fromJson(Map<String, dynamic> json) {
    final rawType = json['evaluationType'];
    final evaluationType = rawType is int &&
            rawType >= 0 &&
            rawType < EvaluationType.values.length
        ? EvaluationType.values[rawType]
        : EvaluationType.exactMatch;

    final rawSteps = json['steps'];
    final steps = rawSteps is List
        ? [
            for (final s in rawSteps)
              if (s is Map)
                EvaluationStep.fromJson({
                  for (final e in s.entries) e.key.toString(): e.value,
                }),
          ]
        : null;

    final rawMetadata = json['metadata'];
    final metadata = rawMetadata is Map
        ? {
            for (final e in rawMetadata.entries) e.key.toString(): e.value,
          }
        : null;

    final rawVersion = json['version'];

    return QuestionEvaluation(
      questionId: json['questionId'] is String ? json['questionId'] as String : '',
      correctAnswer:
          json['correctAnswer'] is String ? json['correctAnswer'] as String : '',
      acceptableAnswers: _stringList(json['acceptableAnswers']),
      evaluationType: evaluationType,
      explanation:
          json['explanation'] is String ? json['explanation'] as String : null,
      steps: steps,
      maxPoints:
          json['maxPoints'] is num ? (json['maxPoints'] as num).toDouble() : null,
      metadata: metadata,
      version: rawVersion is num ? rawVersion.toInt() : 1,
    );
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final e in raw)
        if (e is String) e,
    ];
  }

  factory QuestionEvaluation.fromLegacy({
    required String questionId,
    String? markscheme,
    String? correctAnswer,
    List<String>? options,
    String? explanation,
  }) => QuestionEvaluation(
    questionId: questionId,
    correctAnswer: markscheme ?? correctAnswer ?? '',
    acceptableAnswers: options ?? [],
    evaluationType: EvaluationType.exactMatch,
    explanation: explanation,
  );

  factory QuestionEvaluation.fromLegacyMarkscheme({
    required String questionId,
    required String correctAnswer,
    List<String>? acceptableAnswers,
    String? explanation,
    List<String>? steps,
  }) => QuestionEvaluation(
    questionId: questionId,
    correctAnswer: correctAnswer,
    acceptableAnswers: acceptableAnswers ?? [],
    evaluationType: steps != null && steps.isNotEmpty
        ? EvaluationType.stepBased
        : EvaluationType.exactMatch,
    explanation: explanation,
    steps: steps?.asMap().entries.map((e) => EvaluationStep(
      stepNumber: '${e.key + 1}',
      requiredAnswer: e.value,
      points: 1.0,
    )).toList(),
  );

  QuestionEvaluation copyWith({
    String? questionId,
    String? correctAnswer,
    List<String>? acceptableAnswers,
    EvaluationType? evaluationType,
    String? explanation,
    List<EvaluationStep>? steps,
    double? maxPoints,
    Map<String, dynamic>? metadata,
    int? version,
  }) {
    return QuestionEvaluation(
      questionId: questionId ?? this.questionId,
      correctAnswer: correctAnswer ?? this.correctAnswer,
      acceptableAnswers: acceptableAnswers ?? this.acceptableAnswers,
      evaluationType: evaluationType ?? this.evaluationType,
      explanation: explanation ?? this.explanation,
      steps: steps ?? this.steps,
      maxPoints: maxPoints ?? this.maxPoints,
      metadata: metadata ?? this.metadata,
      version: version ?? this.version,
    );
  }

  bool isMatch(String userAnswer) {
    final normalizedAnswer = userAnswer.normalized;
    final normalizedCorrect = correctAnswer.normalized;

    if (AnswerComparator.areEquivalent(userAnswer, correctAnswer)) return true;

    for (final acceptable in acceptableAnswers) {
      if (AnswerComparator.areEquivalent(userAnswer, acceptable)) return true;
    }

    if (evaluationType == EvaluationType.fuzzyMatch && normalizedAnswer.isNotEmpty) {
      final answerWords = normalizedAnswer.split(' ');
      final correctWords = normalizedCorrect.split(' ');
      if (answerWords.length >= correctWords.length * 0.8) {
        final matchingRatio = answerWords.where((word) => correctWords.contains(word)).length / correctWords.length;
        return matchingRatio > 0.7;
      }
    }

    if (evaluationType == EvaluationType.partialMatch && normalizedAnswer.isNotEmpty && normalizedCorrect.isNotEmpty) {
      final answerWords = normalizedAnswer.split(RegExp(r'\s+')).toSet();
      final correctWords = normalizedCorrect.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
      if (correctWords.isNotEmpty && correctWords.every(answerWords.contains)) return true;
    }

    if (evaluationType == EvaluationType.stepBased && steps != null && steps!.isNotEmpty) {
      final answerLower = userAnswer.normalized;
      return steps!.every((step) => answerLower.contains(step.requiredAnswer.normalized));
    }

    return false;
  }
}

@HiveType(typeId: 15)
class EvaluationStep {
  @HiveField(0)
  final String stepNumber;

  @HiveField(1)
  final String requiredAnswer;

  @HiveField(2)
  final double points;

  @HiveField(3)
  final String? description;

  @HiveField(4)
  final double? partialCredit;

  EvaluationStep({
    required this.stepNumber,
    required this.requiredAnswer,
    required this.points,
    this.description,
    this.partialCredit,
  });

  Map<String, dynamic> toJson() => {
    'stepNumber': stepNumber,
    'requiredAnswer': requiredAnswer,
    'points': points,
    'description': description,
    'partialCredit': partialCredit,
  };

  /// Lenient restore parsing (see `QuestionEvaluation.fromJson`): mistyped
  /// fields fall back to defaults instead of throwing during backup restore.
  factory EvaluationStep.fromJson(Map<String, dynamic> json) => EvaluationStep(
    stepNumber: json['stepNumber'] is String ? json['stepNumber'] as String : '',
    requiredAnswer:
        json['requiredAnswer'] is String ? json['requiredAnswer'] as String : '',
    points: json['points'] is num ? (json['points'] as num).toDouble() : 1.0,
    description: json['description'] is String ? json['description'] as String : null,
    partialCredit:
        json['partialCredit'] is num ? (json['partialCredit'] as num).toDouble() : null,
  );
}