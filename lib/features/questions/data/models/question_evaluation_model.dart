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

  /// Strict restore parsing: a record whose grading fields are missing or
  /// corrupt fails decoding with a [FormatException] instead of being coerced
  /// into a plausible-looking evaluation. In particular an unknown or
  /// out-of-range `evaluationType` must never silently become
  /// [EvaluationType.exactMatch]: that would turn a corrupt record into strict
  /// exact-match grading.
  ///
  /// The restore boundary (`DataBackupService.applyRestore`) logs the failure
  /// with `.w` and skips the record in merge mode, so one malformed evaluation
  /// no longer aborts restoring the remaining boxes; a non-merge restore
  /// surfaces the failure instead of silently dropping data.
  factory QuestionEvaluation.fromJson(Map<String, dynamic> json) {
    final rawQuestionId = json['questionId'];
    if (rawQuestionId is! String || rawQuestionId.isEmpty) {
      throw FormatException(
        'QuestionEvaluation.questionId missing or invalid',
        rawQuestionId,
      );
    }

    final rawCorrectAnswer = json['correctAnswer'];
    if (rawCorrectAnswer is! String) {
      throw FormatException(
        'QuestionEvaluation.correctAnswer missing or invalid',
        rawCorrectAnswer,
      );
    }

    final rawType = json['evaluationType'];
    if (rawType is! int ||
        rawType < 0 ||
        rawType >= EvaluationType.values.length) {
      throw FormatException(
        'QuestionEvaluation.evaluationType missing or out of range',
        rawType,
      );
    }

    final rawSteps = json['steps'];
    List<EvaluationStep>? steps;
    if (rawSteps != null) {
      if (rawSteps is! List) {
        throw FormatException(
          'QuestionEvaluation.steps is not a list',
          rawSteps,
        );
      }
      steps = <EvaluationStep>[];
      for (final rawStep in rawSteps) {
        if (rawStep is! Map) {
          throw FormatException(
            'QuestionEvaluation.steps contains a non-object entry',
            rawStep,
          );
        }
        steps.add(EvaluationStep.fromJson({
          for (final e in rawStep.entries) e.key.toString(): e.value,
        }));
      }
    }

    final rawMetadata = json['metadata'];
    Map<String, dynamic>? metadata;
    if (rawMetadata != null) {
      if (rawMetadata is! Map) {
        throw FormatException(
          'QuestionEvaluation.metadata is not an object',
          rawMetadata,
        );
      }
      metadata = {
        for (final e in rawMetadata.entries) e.key.toString(): e.value,
      };
    }

    final rawMaxPoints = json['maxPoints'];
    if (rawMaxPoints != null && rawMaxPoints is! num) {
      throw FormatException(
        'QuestionEvaluation.maxPoints is not a number',
        rawMaxPoints,
      );
    }

    final rawVersion = json['version'];
    if (rawVersion != null && rawVersion is! num) {
      throw FormatException(
        'QuestionEvaluation.version is not a number',
        rawVersion,
      );
    }

    final rawExplanation = json['explanation'];
    if (rawExplanation != null && rawExplanation is! String) {
      throw FormatException(
        'QuestionEvaluation.explanation is not a string',
        rawExplanation,
      );
    }

    return QuestionEvaluation(
      questionId: rawQuestionId,
      correctAnswer: rawCorrectAnswer,
      acceptableAnswers: _stringList(json['acceptableAnswers']),
      evaluationType: EvaluationType.values[rawType],
      explanation: rawExplanation as String?,
      steps: steps,
      maxPoints: (rawMaxPoints as num?)?.toDouble(),
      metadata: metadata,
      version: (rawVersion as num?)?.toInt() ?? 1,
    );
  }

  /// Decodes an optional list of strings: absent/null yields an empty list,
  /// while anything that is not a list of strings is corrupt and fails
  /// decoding rather than being silently dropped.
  static List<String> _stringList(dynamic raw) {
    if (raw == null) return const [];
    if (raw is! List) {
      throw FormatException(
        'QuestionEvaluation.acceptableAnswers is not a list',
        raw,
      );
    }
    final result = <String>[];
    for (final entry in raw) {
      if (entry is! String) {
        throw FormatException(
          'QuestionEvaluation.acceptableAnswers contains a non-string',
          entry,
        );
      }
      result.add(entry);
    }
    return result;
  }

  factory QuestionEvaluation.fromLegacy({
    required String questionId,
    String? markscheme,
    String? correctAnswer,
    String? explanation,
  }) => QuestionEvaluation(
    questionId: questionId,
    correctAnswer: markscheme ?? correctAnswer ?? '',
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

  /// Matches the answer against the correct answer and the explicit
  /// acceptable alternatives only. Free-text, step-based and file/audio
  /// answers are graded by the LLM evaluator with manual review, never by
  /// substring/keyword heuristics here.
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

  /// Strict restore parsing (see `QuestionEvaluation.fromJson`): a step with
  /// missing or mistyped fields fails decoding instead of silently becoming a
  /// placeholder grading step.
  factory EvaluationStep.fromJson(Map<String, dynamic> json) {
    final stepNumber = json['stepNumber'];
    if (stepNumber is! String) {
      throw FormatException(
        'EvaluationStep.stepNumber missing or invalid',
        stepNumber,
      );
    }
    final requiredAnswer = json['requiredAnswer'];
    if (requiredAnswer is! String) {
      throw FormatException(
        'EvaluationStep.requiredAnswer missing or invalid',
        requiredAnswer,
      );
    }
    final points = json['points'];
    if (points is! num) {
      throw FormatException(
        'EvaluationStep.points missing or invalid',
        points,
      );
    }
    final description = json['description'];
    if (description != null && description is! String) {
      throw FormatException(
        'EvaluationStep.description invalid',
        description,
      );
    }
    final partialCredit = json['partialCredit'];
    if (partialCredit != null && partialCredit is! num) {
      throw FormatException(
        'EvaluationStep.partialCredit invalid',
        partialCredit,
      );
    }
    return EvaluationStep(
      stepNumber: stepNumber,
      requiredAnswer: requiredAnswer,
      points: points.toDouble(),
      description: description as String?,
      partialCredit: (partialCredit as num?)?.toDouble(),
    );
  }
}