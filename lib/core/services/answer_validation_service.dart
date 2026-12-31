import 'dart:convert';

import '../data/enums.dart';
import '../data/models/question_model.dart';
import '../utils/logger.dart';
import 'llm_answer_evaluator.dart';

/// The only submission boundary for practice, exams and inline practice.
/// A null verdict is ungraded and must never be written as a failed attempt.
extension QuestionGrading on LlmAnswerEvaluator {
  static final Logger _logger = const Logger('QuestionGrading');

  Future<bool?> gradeQuestion(Question question, String answer, {String? mediaType}) async {
    final key = question.markscheme;
    if (key == null ||
        key.correctAnswer.trim().isEmpty ||
        answer.trim().isEmpty) {
      return null;
    }
    try {
      final result = await switch (question.type) {
        QuestionType.audioRecording => evaluateAudioRecording(answer, key),
        QuestionType.fileUpload => evaluateFileUpload(answer, key, mediaType: mediaType, questionText: question.text),
        QuestionType.graphDrawing
            when LlmAnswerEvaluator.imageMimeType(answer) != null =>
          evaluateGraphDrawing(answer, key, questionText: question.text),
        // A typed description (keyboard path) is not an image: grade it as
        // text instead of handing it to the multimodal client as base64.
        QuestionType.graphDrawing => evaluateTextAnswer(
          question: question.text,
          options: question.options,
          kind: question.type.name,
          answer: answer,
          markscheme: key,
        ),
        QuestionType.canvas
            when LlmAnswerEvaluator.imageMimeType(answer) != null =>
          evaluateGraphDrawing(answer, key, questionText: question.text),
        _ => evaluateTextAnswer(
          question: question.text,
          options: question.options,
          kind: question.type.name,
          answer: answer,
          markscheme: key,
        ),
      };
      final grade = result.data;
      if (result.isFailure || grade == null || grade.needsManualReview) {
        return null;
      }
      return grade.isCorrect;
    } catch (error, stack) {
      _logger.w('Model grading failed', error, stack);
      return null;
    }
  }
}

/// Keep attachment bytes out of attempt records, history and follow-up prompts.
///
/// Binary answers (canvas / graph drawing PNGs) are reduced to a compact
/// descriptor: the bytes are only needed while grading, never in persisted
/// history, drafts, review text or mentor prompts (#3798).
String answerForHistory(Question question, String answer) {
  if (question.type == QuestionType.fileUpload) {
    return answer.split('||').first;
  }
  switch (question.type) {
    case QuestionType.canvas:
    case QuestionType.graphDrawing:
      return _binaryAnswerForHistory(answer);
    default:
      return answer;
  }
}

/// Prefix of the compact descriptor written in place of a binary answer.
const String binaryAnswerDescriptorPrefix = '[binary-answer ';

/// Whether [answer] is a descriptor produced by [answerForHistory].
bool isBinaryAnswerDescriptor(String answer) =>
    answer.startsWith(binaryAnswerDescriptorPrefix);

/// Compact, non-replayable stand-in for a binary answer.
String binaryAnswerDescriptor(String mimeType, int byteCount) =>
    '$binaryAnswerDescriptorPrefix$mimeType $byteCount bytes]';

/// Whether [answer] carries binary image content: a descriptor or a raw
/// base64 PNG/JPEG payload (legacy rows persisted before #3798).
bool isBinaryAnswer(String answer) =>
    isBinaryAnswerDescriptor(answer) ||
    LlmAnswerEvaluator.imageMimeType(answer) != null;

String _binaryAnswerForHistory(String answer) {
  // A canvas answer may also be recognized text - only actual image
  // payloads are reduced, text answers stay readable.
  final mimeType = LlmAnswerEvaluator.imageMimeType(answer);
  if (mimeType == null) return answer;
  return binaryAnswerDescriptor(mimeType, base64Decode(answer).length);
}
