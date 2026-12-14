import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart'
    as core_eval;
import 'package:studyking/features/teaching/data/models/evaluation_result.dart'
    as teaching_eval;
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/teaching/services/handwriting_grading_service.dart';

class _FakeMultimodalClient extends core_eval.MultimodalLlmClient {
  final core_eval.LlmEvaluation? scripted;
  final bool shouldFail;

  _FakeMultimodalClient({this.scripted, this.shouldFail = false});

  @override
  Future<Result<core_eval.LlmEvaluation>> evaluate({
    required String prompt,
    required String mediaBase64,
    required String mediaType,
  }) async {
    if (shouldFail) return Result.failure('vision unavailable');
    if (scripted != null) return Result.success(scripted!);
    return Result.success(
      const core_eval.LlmEvaluation(
        isCorrect: true,
        score: 0.9,
        feedback: 'Well solved.',
        confidence: 0.9,
      ),
    );
  }
}

class _FakeTranscription extends core_eval.TranscriptionService {
  @override
  Future<Result<String>> transcribe(String audioData) async {
    return Result.success('transcript');
  }
}

core_eval.LlmAnswerEvaluator _evaluatorWith({
  core_eval.LlmEvaluation? scripted,
  bool shouldFail = false,
  double threshold = 0.5,
}) {
  return core_eval.LlmAnswerEvaluator(
    llmClient: _FakeMultimodalClient(
      scripted: scripted,
      shouldFail: shouldFail,
    ),
    transcriptionService: _FakeTranscription(),
    messages: core_eval.ValidationMessagesForEvaluator.english,
    lowConfidenceThreshold: threshold,
  );
}

String _pngBase64() {
  // Minimal PNG header bytes; recognized as drawable image content.
  final bytes = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00];
  return base64Encode(bytes);
}

class _FakeLlmService extends LlmService {
  String streamResponse = 'Tutor interpretation of your handwriting.';

  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
        );

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async {
    return Result.success('{"score": 0.8, "explanation": "Good"}');
  }

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    yield streamResponse;
  }
}

class _FakeExerciseEvaluator extends ExerciseEvaluator {
  _FakeExerciseEvaluator()
      : super(
          llmService: _FakeLlmService(),
          modelId: 'test-model',
          localeName: 'en',
        );

  @override
  Future<Result<teaching_eval.EvaluationResult>> evaluate({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
    String? systemPrompt,
    String? userPrompt,
  }) async {
    return Result.success(
      teaching_eval.EvaluationResult(score: 0.8, explanation: 'Good'),
    );
  }
}

ConversationManager _managerWith({
  core_eval.LlmAnswerEvaluator? evaluator,
  HandwritingGradingService? gradingService,
}) {
  return ConversationManager(
    llmService: _FakeLlmService(),
    modelId: 'test-model',
    sessionId: 'test-session',
    studentId: 'student-1',
    topicTitle: 'Fractions',
    subjectId: 'math',
    topicId: 'topic-1',
    exerciseEvaluator: _FakeExerciseEvaluator(),
    localeName: 'en',
    handwritingGradingService: gradingService ??
        HandwritingGradingService(evaluator: evaluator),
  );
}

void main() {
  group('HandwritingGradingService', () {
    test('empty image is flagged manual review, never correct', () async {
      final service = HandwritingGradingService(
        evaluator: _evaluatorWith(),
      );

      final result = await service.gradeCanvasSubmission(base64Image: '   ');

      expect(result.isSuccess, isTrue);
      final outcome = result.data!;
      expect(outcome.isCorrect, isFalse);
      expect(outcome.needsManualReview, isTrue);
      expect(outcome.score, equals(0.0));
      expect(outcome.feedback, isNotEmpty);
      expect(outcome.stepFeedback, contains('Next:'));
    });

    test('invalid base64 is flagged manual review, never correct', () async {
      final service = HandwritingGradingService(
        evaluator: _evaluatorWith(),
      );

      final result = await service.gradeCanvasSubmission(
        base64Image: '!!!not-base64!!!',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isTrue);
    });

    test('missing evaluator flags manual review instead of passing', () async {
      final service = HandwritingGradingService();

      final result = await service.gradeCanvasSubmission(
        base64Image: _pngBase64(),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isTrue);
    });

    test('vision failure flags manual review instead of passing', () async {
      final service = HandwritingGradingService(
        evaluator: _evaluatorWith(shouldFail: true),
      );

      final result = await service.gradeCanvasSubmission(
        base64Image: _pngBase64(),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.stepFeedback, contains('Next:'));
    });

    test('low confidence vision result is manual review, not correct',
        () async {
      final service = HandwritingGradingService(
        evaluator: _evaluatorWith(
          scripted: const core_eval.LlmEvaluation(
            isCorrect: true,
            score: 0.9,
            feedback: 'Looks good.',
            confidence: 0.1,
          ),
        ),
      );

      final result = await service.gradeCanvasSubmission(
        base64Image: _pngBase64(),
        questionText: 'Solve 1/2 + 1/4',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.score, equals(0.0));
    });

    test('confident correct grade carries step feedback', () async {
      final service = HandwritingGradingService(
        evaluator: _evaluatorWith(
          scripted: const core_eval.LlmEvaluation(
            isCorrect: true,
            score: 0.9,
            feedback: 'All steps correct.',
            confidence: 0.95,
          ),
        ),
      );

      final result = await service.gradeCanvasSubmission(
        base64Image: _pngBase64(),
        questionText: 'Solve 2 + 2',
      );

      expect(result.isSuccess, isTrue);
      final outcome = result.data!;
      expect(outcome.isCorrect, isTrue);
      expect(outcome.needsManualReview, isFalse);
      expect(outcome.score, greaterThanOrEqualTo(0.7));
      expect(outcome.stepFeedback, contains('Next:'));
      expect(outcome.stepFeedback, contains('Solve 2 + 2'));
    });

    test('low score grade is incorrect with corrective next step', () async {
      final service = HandwritingGradingService(
        evaluator: _evaluatorWith(
          scripted: const core_eval.LlmEvaluation(
            isCorrect: false,
            score: 0.2,
            feedback: 'First step is wrong.',
            confidence: 0.9,
          ),
        ),
      );

      final result = await service.gradeCanvasSubmission(
        base64Image: _pngBase64(),
        questionText: 'Solve 3x = 9',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isFalse);
      expect(result.data!.stepFeedback, contains('First step is wrong'));
      expect(result.data!.stepFeedback, contains('first step'));
    });

    test('data URL prefix is accepted', () async {
      final service = HandwritingGradingService(
        evaluator: _evaluatorWith(),
      );

      final result = await service.gradeCanvasSubmission(
        base64Image: 'data:image/png;base64,${_pngBase64()}',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(result.data!.isCorrect, isTrue);
    });
  });

  group('ConversationManager handwriting inline input', () {
    test('isExercisePhase reflects exercise step', () async {
      final manager = _managerWith(evaluator: _evaluatorWith());
      await manager.initialize();

      expect(manager.isExercisePhase, isFalse);

      manager.transitionToExercise();
      expect(manager.isExercisePhase, isTrue);
    });

    test('gradeHandwritingSubmission without service flags manual review',
        () async {
      final manager = ConversationManager(
        llmService: _FakeLlmService(),
        modelId: 'test-model',
        sessionId: 's1',
        studentId: 'stu',
        topicTitle: 'Algebra',
        subjectId: 'math',
        topicId: 't1',
        exerciseEvaluator: _FakeExerciseEvaluator(),
        localeName: 'en',
      );
      await manager.initialize();

      final result = await manager.gradeHandwritingSubmission(_pngBase64());

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isTrue);
    });

    test('submitHandwritingSolution records exercise and streams tutor reply',
        () async {
      final manager = _managerWith(evaluator: _evaluatorWith());
      await manager.initialize();
      manager.transitionToExercise();

      final chunks = await manager
          .submitHandwritingSolution(_pngBase64(), recognizedText: 'x = 3')
          .toList();

      expect(chunks.join(), contains('Tutor interpretation'));
      expect(manager.exerciseCount, equals(1));
      expect(manager.correctCount, equals(1));
      expect(manager.evaluatedExercises, hasLength(1));
      expect(
        manager.evaluatedExercises.first.studentAnswer,
        contains('x = 3'),
      );
      expect(manager.phase, equals(ConversationPhase.feedback));
      expect(manager.lastEvaluationResult, isNotNull);
    });

    test('unevaluatable handwriting is recorded incorrect, never correct',
        () async {
      final manager = _managerWith(evaluator: null);
      await manager.initialize();
      manager.transitionToExercise();

      final chunks = await manager
          .submitHandwritingSolution('   ')
          .toList();

      expect(chunks.join(), isNotEmpty);
      expect(manager.exerciseCount, equals(1));
      expect(manager.correctCount, equals(0));
      expect(manager.evaluatedExercises, hasLength(1));
      expect(manager.evaluatedExercises.first.isCorrect, isFalse);
      expect(
        manager.evaluatedExercises.first.result.explanation,
        contains('manual review'),
      );
    });

    test('handwriting uses current exercise question when present', () async {
      final manager = _managerWith(evaluator: _evaluatorWith());
      await manager.initialize();
      manager.transitionToExercise();
      // Simulate the tutor having asked an exercise (capture path).
      // Send an exercise request first so _lastExerciseQuestion is set.
      await manager.sendMessage('give me an exercise').toList();
      final captured = manager.capturedExerciseQuestion;
      expect(captured, isNotEmpty);

      manager.transitionToExercise();
      await manager
          .submitHandwritingSolution(_pngBase64(), recognizedText: '4')
          .toList();

      expect(manager.evaluatedExercises.last.questionText, equals(captured));
    });
  });
}
