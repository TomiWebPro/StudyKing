import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/questions/services/question_validator.dart';

/// One LLM-generated question, sanitized into typed values (#2156).
///
/// LLM output is untrusted: a field can arrive with the wrong JSON type
/// (`{"options": "A,B"}`, `{"explanation": 42}`, `{"acceptableAnswers": ["ok", 42]}`).
/// Casting those directly threw out of validation, discarded valid siblings
/// and could re-run generation over the whole document. Every consumer of raw
/// question data - validation, persistence and both the chunked and the
/// single-call generation paths - goes through [fromLlm] instead, so a
/// malformed item is rejected once with a logged reason while the rest of the
/// batch continues.
class GeneratedQuestion {
  static final Logger _logger = const Logger('GeneratedQuestion');

  final String text;
  final QuestionType type;
  final List<String> options;
  final String correctAnswer;
  final List<String> acceptableAnswers;
  final String? explanation;

  const GeneratedQuestion({
    required this.text,
    required this.type,
    required this.options,
    required this.correctAnswer,
    required this.acceptableAnswers,
    required this.explanation,
  });

  /// Sanitizes and validates one raw LLM question map.
  ///
  /// Fields are read with [LlmJson]'s typed helpers (mistyped fields are
  /// logged and collected as reasons), then the shared [QuestionValidator]
  /// applies the structural rules to the sanitized values. Returns a failure
  /// carrying every reason when the item is malformed; the caller skips only
  /// that item.
  static Result<GeneratedQuestion> fromLlm(
    Map<String, dynamic> qData, {
    QuestionValidator validator = const QuestionValidator(),
    List<String> allowedTypes = QuestionValidator.defaultAllowedTypes,
    QuestionDataValidator? extraValidator,
    required String context,
  }) {
    final fieldErrors = <String>[];
    final text =
        LlmJson.stringField(qData, 'text', context: context, errors: fieldErrors) ??
            '';
    final typeStr =
        LlmJson.stringField(qData, 'type', context: context, errors: fieldErrors) ??
            'singleChoice';
    final options =
        LlmJson.stringListField(qData, 'options', context: context, errors: fieldErrors);
    final correctAnswer =
        LlmJson.stringField(qData, 'correctAnswer', context: context, errors: fieldErrors) ??
            '';
    final acceptableAnswers = LlmJson.stringListField(
      qData,
      'acceptableAnswers',
      context: context,
      errors: fieldErrors,
    );
    final explanation =
        LlmJson.stringField(qData, 'explanation', context: context, errors: fieldErrors);

    final reasons = <String>[
      ...fieldErrors,
      ...validator.validateData(
        // Keep any extra keys the caller's [extraValidator] may inspect,
        // but hand it the sanitized values for the fields we own.
        <String, dynamic>{
          ...qData,
          'text': text,
          'type': typeStr,
          'options': options,
          'correctAnswer': correctAnswer,
          'acceptableAnswers': acceptableAnswers,
          'explanation': explanation ?? '',
        },
        allowedTypes: allowedTypes,
        extraValidator: extraValidator,
      ),
    ];
    if (reasons.isNotEmpty) {
      _logger.w('$context: rejecting malformed question: ${reasons.join(', ')}');
      return Result.failure('$context: ${reasons.join(', ')}');
    }

    final questionType = QuestionValidator.parseQuestionType(typeStr);
    if (questionType == null) {
      // validateData already flags unknown types; kept as a total guard.
      _logger.w('$context: unknown question type "$typeStr"');
      return Result.failure('$context: unknown question type "$typeStr"');
    }

    return Result.success(
      GeneratedQuestion(
        text: text,
        type: questionType,
        options: options,
        correctAnswer: correctAnswer,
        acceptableAnswers: acceptableAnswers.isNotEmpty
            ? acceptableAnswers
            : (correctAnswer.isNotEmpty ? <String>[correctAnswer] : const []),
        explanation: explanation,
      ),
    );
  }

  /// Builds the persistable [Question] linked to [sourceId], [subjectId] and
  /// [topicId]. AI-generated questions always start as
  /// [ValidationStatus.pending] until a human/validator approves them
  /// (vision_next_term.md §4.3; agent_must_read.md §9).
  Question toQuestion({
    required String id,
    required String subjectId,
    required String topicId,
    required String sourceId,
    String? model,
    List<String> tags = const [],
    DateTime? now,
  }) {
    final timestamp = now ?? DateTime.now();
    return Question(
      id: id,
      text: text,
      type: type,
      subjectId: subjectId,
      topicId: topicId,
      sourceIds: [sourceId],
      options: options,
      model: model,
      tags: tags,
      markscheme: Markscheme(
        questionId: id,
        correctAnswer: correctAnswer,
        explanation: explanation,
        acceptableAnswers: acceptableAnswers,
      ),
      createdAt: timestamp,
      updatedAt: timestamp,
      validationStatus: ValidationStatus.pending,
    );
  }
}
