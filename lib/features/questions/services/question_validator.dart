import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Extra caller-supplied check over raw generated question data (#2746).
/// The shared [QuestionValidator] always applies its structural rules;
/// this hook only adds to them.
typedef QuestionDataValidator = bool Function(Map<String, dynamic> questionData);

/// The one structural validator for generated questions (#2746).
///
/// Used at generation time (raw LLM question data, before persistence) and
/// again by the ingestion pipeline's validating stage (persisted
/// [Question]s, re-read from the repository) so both paths enforce exactly
/// the same rules and drive the same `pending -> pending/needsReview`
/// [ValidationStatus] lifecycle: passing the structural rules never approves
/// a question (#3309), because structure says nothing about whether the
/// stored answer key is correct. Only a human/validator review approves.
/// Rich-answer evaluation (#2420) validates student *answers*, not question
/// structure, and stays fail-closed there.
class QuestionValidator {
  /// Question type names accepted by default at generation time.
  static const List<String> defaultAllowedTypes = [
    'singleChoice',
    'multiChoice',
    'typedAnswer',
    'mathExpression',
    'essay',
    'canvas',
    'graphDrawing',
    'stepByStep',
    'fileUpload',
    'audioRecording',
  ];

  const QuestionValidator();

  static QuestionType? parseQuestionType(String typeStr) {
    for (final t in QuestionType.values) {
      if (t.name == typeStr) return t;
    }
    return null;
  }

  /// Structural reasons raw generated [qData] is invalid (empty = valid).
  ///
  /// Mirrors the rules the pipeline historically applied inline at
  /// generation time: non-empty text, allowed/known type, type-specific
  /// answer-key rules, and a non-empty explanation.
  List<String> validateData(
    Map<String, dynamic> qData, {
    List<String> allowedTypes = defaultAllowedTypes,
    QuestionDataValidator? extraValidator,
  }) {
    final reasons = <String>[];

    String readString(String field, [String fallback = '']) {
      final value = qData[field];
      if (value == null) return fallback;
      if (value is String) return value;
      reasons.add('invalid $field');
      return fallback;
    }

    final rawOptions = qData['options'];
    if (rawOptions != null &&
        (rawOptions is! List || rawOptions.any((value) => value is! String))) {
      reasons.add('invalid options');
    }

    final text = readString('text');
    if (text.normalized.isEmpty) reasons.add('empty text');

    final typeStr =
        qData['type'] is String ? qData['type'] as String : 'singleChoice';
    if (!allowedTypes.contains(typeStr)) {
      reasons.add('disallowed type: $typeStr');
    }

    final questionType = parseQuestionType(typeStr);
    if (questionType == null) {
      reasons.add('unknown type: $typeStr');
    } else {
      reasons.addAll(
        _answerKeyReasons(
          type: questionType,
          correctAnswer: readString('correctAnswer'),
          acceptableAnswers: qData['acceptableAnswers'] is List
              ? (qData['acceptableAnswers'] as List)
                    .whereType<String>()
                    .toList()
              : const [],
          options: rawOptions is List
              ? rawOptions.whereType<String>().toList()
              : const [],
        ),
      );
    }

    final explanation = readString('explanation');
    if (explanation.normalized.isEmpty) reasons.add('empty explanation');

    if (extraValidator != null && !extraValidator(qData)) {
      reasons.add('rejected by extra validator');
    }

    return reasons;
  }

  /// Whether raw generated [qData] passes [validateData].
  bool isValidData(
    Map<String, dynamic> qData, {
    List<String> allowedTypes = defaultAllowedTypes,
    QuestionDataValidator? extraValidator,
  }) =>
      validateData(
        qData,
        allowedTypes: allowedTypes,
        extraValidator: extraValidator,
      ).isEmpty;

  /// Structural reasons a persisted [question] is invalid (empty = valid).
  ///
  /// [seenNormalizedTexts], when given, is the set of normalized texts
  /// already accepted in this validation pass: a question whose normalized
  /// text is already present is flagged as a duplicate. The caller owns
  /// adding texts to the set.
  List<String> validateQuestion(
    Question question, {
    Set<String>? seenNormalizedTexts,
  }) {
    final reasons = <String>[];

    final normalizedText = question.text.normalized;
    if (normalizedText.isEmpty) reasons.add('empty text');
    if (seenNormalizedTexts != null &&
        normalizedText.isNotEmpty &&
        seenNormalizedTexts.contains(normalizedText)) {
      reasons.add('duplicate text');
    }

    final markscheme = question.markscheme;
    reasons.addAll(_answerKeyReasons(
      type: question.type,
      correctAnswer: markscheme?.correctAnswer ?? '',
      acceptableAnswers: markscheme?.acceptableAnswers ?? const [],
      options: question.options,
    ));

    final explanation =
        (markscheme?.explanation ?? question.explanation ?? '').normalized;
    if (explanation.isEmpty) reasons.add('empty explanation');

    return reasons;
  }

  /// The [ValidationStatus] structural validation alone can justify:
  /// `pending` when [reasons] is empty (well-formed, key still unchecked),
  /// otherwise `needsReview`. It never returns `approved` (#3309): approval
  /// requires independent key verification, which this validator cannot do.
  ValidationStatus statusForReasons(List<String> reasons) =>
      reasons.isEmpty ? ValidationStatus.pending : ValidationStatus.needsReview;

  List<String> _answerKeyReasons({
    required QuestionType type,
    required String correctAnswer,
    required List<String> acceptableAnswers,
    required List<String> options,
  }) {
    final reasons = <String>[];
    switch (type) {
      case QuestionType.singleChoice:
        if (options.length < 2) reasons.add('fewer than 2 options');
        if (correctAnswer.normalized.isEmpty) {
          reasons.add('empty correct answer');
        } else if (!options
            .any((o) => o.normalized == correctAnswer.normalized)) {
          reasons.add('correct answer not in options');
        }
        break;
      case QuestionType.multiChoice:
        // Multi-answer keys are separator-joined; their normalization is
        // owned by the multi-answer pipeline (#1967), so keep exact
        // membership here until that lands.
        if (options.length < 2) reasons.add('fewer than 2 options');
        if (correctAnswer.normalized.isEmpty) {
          reasons.add('empty correct answer');
        } else if (!_matchesOptions(type, correctAnswer, options)) {
          reasons.add('correct answer not in options');
        }
        break;
      case QuestionType.typedAnswer:
      case QuestionType.mathExpression:
      case QuestionType.essay:
        if (correctAnswer.normalized.isEmpty &&
            acceptableAnswers.every((a) => a.normalized.isEmpty)) {
          reasons.add('empty correct answer');
        }
        break;
      case QuestionType.canvas:
      case QuestionType.graphDrawing:
      case QuestionType.stepByStep:
      case QuestionType.fileUpload:
      case QuestionType.audioRecording:
        break;
    }
    return reasons;
  }

  /// Whether the stored key points at real options: a single choice is one
  /// option text; a multi-choice key is the shared multi-answer encoding
  /// (',', legacy '||') whose every label must resolve to an option.
  bool _matchesOptions(
    QuestionType type,
    String correctAnswer,
    List<String> options,
  ) {
    if (type != QuestionType.multiChoice) {
      return options.contains(correctAnswer);
    }
    final labels = MultiAnswerCodec.answerSet(correctAnswer);
    return labels.isNotEmpty &&
        labels.every(
          (label) => options.any((option) => option.normalized == label),
        );
  }
}
