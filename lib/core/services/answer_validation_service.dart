import '../data/enums.dart';
import '../data/models/question_model.dart';
import '../utils/logger.dart';
import 'llm_answer_evaluator.dart';

/// The only submission boundary for practice, exams and inline practice.
/// A null verdict is ungraded and must never be written as a failed attempt.
extension QuestionGrading on LlmAnswerEvaluator {
  Future<bool?> gradeQuestion(Question question, String answer) async {
    final key = question.markscheme;
    if (key == null ||
        key.correctAnswer.trim().isEmpty ||
        answer.trim().isEmpty) {
      return null;
    }
    try {
      final result = await switch (question.type) {
        QuestionType.audioRecording => evaluateAudioRecording(answer, key),
        QuestionType.fileUpload => evaluateFileUpload(answer, key),
        QuestionType.graphDrawing
            when LlmAnswerEvaluator.imageMimeType(answer) != null =>
          evaluateGraphDrawing(answer, key),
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
          evaluateGraphDrawing(answer, key),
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
      const Logger('QuestionGrading').w('Model grading failed', error, stack);
      return null;
    }
  }
}

/// Keep attachment bytes out of attempt records, history and follow-up prompts.
String answerForHistory(Question question, String answer) =>
    question.type == QuestionType.fileUpload
    ? answer.split('||').first
    : answer;
