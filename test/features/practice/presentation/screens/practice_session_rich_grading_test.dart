import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/audio_recording_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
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
    feedback: 'Does not match',
  );
  int graphCalls = 0;
  int canvasCalls = 0;
  int audioCalls = 0;
  String? lastDrawing;
  String? lastCanvas;
  String? lastAudio;

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme,
  ) async {
    graphCalls++;
    lastDrawing = drawingBase64;
    return Result.success(nextResult);
  }

  @override
  Future<Result<EvaluationResult>> evaluateCanvasDrawing(
    String drawingBase64,
    Markscheme? markscheme,
  ) async {
    canvasCalls++;
    lastCanvas = drawingBase64;
    return Result.success(nextResult);
  }

  @override
  Future<Result<EvaluationResult>> evaluateAudioRecording(
    String audioData,
    Markscheme? markscheme,
  ) async {
    audioCalls++;
    lastAudio = audioData;
    return Result.success(nextResult);
  }
}

/// Hand-written fake recorder capturing the verdict the screen chose to
/// persist in mastery.
class _CapturingMasteryRecorder extends FakeMasteryRecorder {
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
  group('PracticeSessionScreen rich grading (#2420)', () {
    Future<void> openRichQuestion(
      WidgetTester tester, {
      required QuestionType type,
      required _FakeEvaluator evaluator,
      required _CapturingMasteryRecorder recorder,
    }) async {
      await tester.pumpWidget(sessionApp(
        result: Result.success([
          question(
            id: 'q-rich',
            text: 'Rich question',
            type: type,
            markschemeText: 'expected',
          ),
        ]),
        masteryRecorder: recorder,
        llmEvaluator: evaluator,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();
    }

    Future<void> submitDrawing(WidgetTester tester) async {
      // Simulate the widget's completed-drawing save (a non-empty
      // squiggle), which is what sets the screen's current answer.
      tester
          .widget<GraphDrawingWidget>(find.byType(GraphDrawingWidget))
          .onDrawingComplete(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      await tester.pump();
      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
    }

    Future<void> submitCanvas(WidgetTester tester) async {
      // A canvas save emits PNG bytes; the screen must treat them as an
      // image answer (rich path), never as recognized text.
      tester
          .widget<CanvasDrawingWidget>(find.byType(CanvasDrawingWidget))
          .onDrawingComplete(Uint8List.fromList(
              [0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5, 6]));
      await tester.pump();
      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
    }

    testWidgets('drawing is correct only when the evaluator says so',
        (tester) async {
      final evaluator = _FakeEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: true,
          score: 1.0,
          feedback: 'Matches',
        );
      final recorder = _CapturingMasteryRecorder();
      await openRichQuestion(
        tester,
        type: QuestionType.graphDrawing,
        evaluator: evaluator,
        recorder: recorder,
      );
      await submitDrawing(tester);

      expect(evaluator.graphCalls, 1);
      expect(evaluator.lastDrawing, isNotNull);
      expect(evaluator.lastDrawing, isNotEmpty);
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isTrue);
    });

    testWidgets('an incorrect drawing is never graded correct',
        (tester) async {
      final evaluator = _FakeEvaluator(); // defaults to incorrect
      final recorder = _CapturingMasteryRecorder();
      await openRichQuestion(
        tester,
        type: QuestionType.graphDrawing,
        evaluator: evaluator,
        recorder: recorder,
      );
      await submitDrawing(tester);

      // The evaluator was consulted and its incorrect verdict (not the
      // old sync stub's auto-correct for any non-empty drawing) is what
      // got recorded in mastery and shown.
      expect(evaluator.graphCalls, 1);
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isFalse);
      final feedback = tester.widget<PracticeFeedbackWidget>(
        find.byType(PracticeFeedbackWidget),
      );
      expect(feedback.isCorrect, isFalse);
    });

    testWidgets(
        'audio is judged by the evaluator, not by its file path',
        (tester) async {
      final evaluator = _FakeEvaluator(); // defaults to incorrect
      final recorder = _CapturingMasteryRecorder();
      await openRichQuestion(
        tester,
        type: QuestionType.audioRecording,
        evaluator: evaluator,
        recorder: recorder,
      );

      // The recording path contains the expected answer text; the old
      // stub compared the path string and graded it correct. The
      // evaluator (transcription-based) must decide instead.
      tester
          .widget<AudioRecordingWidget>(find.byType(AudioRecordingWidget))
          .onAnswerChanged('/tmp/expected.m4a');
      await tester.pump();
      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();

      expect(evaluator.audioCalls, 1);
      expect(evaluator.lastAudio, '/tmp/expected.m4a');
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isFalse);
    });

    testWidgets('image canvas answer is graded by the evaluator, not the sync stub',
        (tester) async {
      final evaluator = _FakeEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: true,
          score: 1.0,
          feedback: 'Sketch matches',
        );
      final recorder = _CapturingMasteryRecorder();
      await openRichQuestion(
        tester,
        type: QuestionType.canvas,
        evaluator: evaluator,
        recorder: recorder,
      );
      await submitCanvas(tester);

      // The old sync stub marked any non-empty drawing correct. The
      // evaluator must decide, and its verdict is what mastery records.
      expect(evaluator.canvasCalls, 1);
      expect(evaluator.lastCanvas, isNotNull);
      expect(evaluator.lastCanvas, isNotEmpty);
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isTrue);
    });

    testWidgets('manual-review canvas outcome skips the mastery write',
        (tester) async {
      final evaluator = _FakeEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: false,
          score: 0.0,
          feedback: 'Needs a human',
          needsManualReview: true,
        );
      final recorder = _CapturingMasteryRecorder();
      await openRichQuestion(
        tester,
        type: QuestionType.canvas,
        evaluator: evaluator,
        recorder: recorder,
      );
      await submitCanvas(tester);

      expect(evaluator.canvasCalls, 1);
      // An ungraded answer must never persist an attempt/SM-2/mastery.
      expect(recorder.callCount, 0);
      // The question is still submitted with feedback and one answer record.
      expect(find.byType(PracticeFeedbackWidget), findsOneWidget);
      final feedback = tester.widget<PracticeFeedbackWidget>(
        find.byType(PracticeFeedbackWidget),
      );
      expect(feedback.isCorrect, isFalse);
    });
  });
}
