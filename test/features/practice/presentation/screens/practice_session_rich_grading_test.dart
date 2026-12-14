import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();

/// Hand-written fake evaluator: returns a test-controlled verdict and
/// records every rich evaluation it is asked to perform.
class _FakeEvaluator extends LlmAnswerEvaluator {
  _FakeEvaluator()
      : super(
          llmClient: UnavailableMultimodalLlmClient(),
          transcriptionService: UnavailableTranscriptionService(),
          messages: ValidationMessagesForEvaluator.english,
        );

  EvaluationResult nextResult = const EvaluationResult(
    isCorrect: false,
    score: 0.0,
    feedback: 'Drawing does not match',
  );
  int graphCalls = 0;
  String? lastDrawing;

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme,
  ) async {
    graphCalls++;
    lastDrawing = drawingBase64;
    return Result.success(nextResult);
  }
}

/// Hand-written fake recorder capturing the verdict the screen chose to
/// persist in mastery.
class _CapturingMasteryRecorder extends MasteryRecorder {
  _CapturingMasteryRecorder()
      : super(
          masteryGraphService: FakeMasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: FakeAttemptRepository(),
          questionMasteryRepo: QuestionMasteryStateRepository(),
          questionRepo: FakeQuestionRepository(Result.success(const [])),
        );

  int callCount = 0;
  bool? lastIsCorrect;

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
  }) async {
    callCount++;
    lastIsCorrect = isCorrect;
    return Result.success(null);
  }
}

void main() {
  group('PracticeSessionScreen rich grading', () {
    Future<void> submitGraphDrawing(
      WidgetTester tester, {
      required _FakeEvaluator evaluator,
      required _CapturingMasteryRecorder recorder,
    }) async {
      await tester.pumpWidget(sessionApp(
        result: Result.success([
          question(
            id: 'q-graph',
            text: 'Draw y = 2x',
            type: QuestionType.graphDrawing,
            markschemeText: 'y=2x',
          ),
        ]),
        masteryRecorder: recorder,
        llmEvaluator: evaluator,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      // Simulate the widget's completed-drawing save (a non-empty
      // squiggle), which is what sets the screen's current answer.
      final drawingWidget = tester.widget<GraphDrawingWidget>(
        find.byType(GraphDrawingWidget),
      );
      drawingWidget.onDrawingComplete(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      await tester.pump();

      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'awaits the evaluator for a graph drawing and records its incorrect verdict',
        (tester) async {
      final evaluator = _FakeEvaluator();
      final recorder = _CapturingMasteryRecorder();

      await submitGraphDrawing(tester, evaluator: evaluator, recorder: recorder);

      // The evaluator was consulted with the submitted drawing...
      expect(evaluator.graphCalls, 1);
      expect(evaluator.lastDrawing, isNotNull);
      expect(evaluator.lastDrawing, isNotEmpty);
      // ...and its "incorrect" verdict (not the old sync stub's
      // auto-correct) is what got recorded in mastery and shown.
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isFalse);
      final feedback = tester.widget<PracticeFeedbackWidget>(
        find.byType(PracticeFeedbackWidget),
      );
      expect(feedback.isCorrect, isFalse);
    });

    testWidgets(
        'records the evaluator correct verdict for a graph drawing',
        (tester) async {
      final evaluator = _FakeEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: true,
          score: 1.0,
          feedback: 'Matches',
        );
      final recorder = _CapturingMasteryRecorder();

      await submitGraphDrawing(tester, evaluator: evaluator, recorder: recorder);

      expect(evaluator.graphCalls, 1);
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isTrue);
    });
  });
}
