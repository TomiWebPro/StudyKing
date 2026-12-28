import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

/// Offline fixture for widget tests that exercise navigation and recording.
class WidgetTestGrader extends LlmAnswerEvaluator {
  WidgetTestGrader()
    : super(
        llmClient: UnavailableMultimodalLlmClient(),
        transcriptionService: UnavailableTranscriptionService(),
        messages: ValidationMessagesForEvaluator.english,
      );

  @override
  Future<Result<EvaluationResult>> evaluateTextAnswer({
    required String question,
    required String answer,
    required Markscheme markscheme,
    List<String> options = const [],
    String kind = 'written answer',
  }) async {
    final correct = markscheme.isMatch(answer);
    return Result.success(
      EvaluationResult(
        isCorrect: correct,
        score: correct ? 1 : 0,
        feedback: 'test verdict',
      ),
    );
  }

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme, {
    String? questionText,
  }) async => Result.success(
    const EvaluationResult(isCorrect: true, score: 1, feedback: 'test drawing'),
  );
}
