import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/services/handwriting_recognition_service.dart';

class _FakeLlmAnswerEvaluator extends LlmAnswerEvaluator {
  EvaluationResult? nextResult;
  bool shouldFail = false;
  int graphCalls = 0;
  int fileCalls = 0;
  int audioCalls = 0;
  String? lastAudioData;
  String? lastDrawing;

  _FakeLlmAnswerEvaluator()
      : super(
          llmClient: UnavailableMultimodalLlmClient(),
          transcriptionService: UnavailableTranscriptionService(),
          messages: ValidationMessagesForEvaluator.english,
        );

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme,
  ) async {
    graphCalls++;
    lastDrawing = drawingBase64;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }

  @override
  Future<Result<EvaluationResult>> evaluateFileUpload(
    String fileData,
    Markscheme? markscheme,
  ) async {
    fileCalls++;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }

  @override
  Future<Result<EvaluationResult>> evaluateAudioRecording(
    String audioData,
    Markscheme? markscheme,
  ) async {
    audioCalls++;
    lastAudioData = audioData;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }
}

Question _question({
  required String id,
  required QuestionType type,
  String correctAnswer = '',
  List<String> acceptableAnswers = const [],
}) {
  return Question(
    id: id,
    text: 'Test question',
    type: type,
    subjectId: 'subject-a',
    topicId: 'topic-a',
    markscheme: Markscheme(
      questionId: id,
      correctAnswer: correctAnswer,
      acceptableAnswers: acceptableAnswers,
    ),
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

void main() {
  group('AnswerValidationService', () {
    late AnswerValidationService service;

    setUp(() {
      service = AnswerValidationService(messages: ValidationMessages.english);
    });

    test('returns incorrect result when markscheme is null', () {
      final question = Question(
        id: 'q-no-ms',
        text: 'No markscheme',
        type: QuestionType.typedAnswer,
        subjectId: 's1',
        topicId: 't1',
        markscheme: null,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final result = service.validateAnswerForQuestion(question, 'any answer');
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('No markscheme'));
    });

    test('validates correct typed answer', () {
      final question = _question(
        id: 'q1',
        type: QuestionType.typedAnswer,
        correctAnswer: 'Paris',
      );

      final result = service.validateAnswerForQuestion(question, 'Paris');
      expect(result.isCorrect, isTrue);
    });

    test('validates incorrect typed answer', () {
      final question = _question(
        id: 'q2',
        type: QuestionType.typedAnswer,
        correctAnswer: 'Paris',
      );

      final result = service.validateAnswerForQuestion(question, 'London');
      expect(result.isCorrect, isFalse);
    });

    test('caches validator for same question', () {
      final question = _question(
        id: 'q-cache',
        type: QuestionType.typedAnswer,
        correctAnswer: '42',
      );

      final result1 = service.validateAnswerForQuestion(question, '42');
      final result2 = service.validateAnswerForQuestion(question, '42');
      expect(result1.isCorrect, isTrue);
      expect(result2.isCorrect, isTrue);
    });

    test('cache miss on first call', () {
      final question = _question(
        id: 'q-first',
        type: QuestionType.typedAnswer,
        correctAnswer: 'first',
      );
      final result = service.validateAnswerForQuestion(question, 'first');
      expect(result.isCorrect, isTrue);
    });

    test('cache hit on repeated call with same markscheme', () {
      final q1 = _question(id: 'q-hit', type: QuestionType.typedAnswer, correctAnswer: 'A');
      final q2 = _question(id: 'q-hit', type: QuestionType.typedAnswer, correctAnswer: 'A');

      expect(service.validateAnswerForQuestion(q1, 'A').isCorrect, isTrue);
      expect(service.validateAnswerForQuestion(q2, 'A').isCorrect, isTrue);
    });

    test('invalidates cache when markscheme changes', () {
      final question1 = _question(
        id: 'q-change',
        type: QuestionType.typedAnswer,
        correctAnswer: 'old',
      );
      final question2 = _question(
        id: 'q-change',
        type: QuestionType.typedAnswer,
        correctAnswer: 'new',
      );

      final result1 = service.validateAnswerForQuestion(question1, 'old');
      expect(result1.isCorrect, isTrue);

      final result2 = service.validateAnswerForQuestion(question2, 'new');
      expect(result2.isCorrect, isTrue);
    });

    test('invalidates cache when acceptableAnswers change', () {
      final q1 = _question(
        id: 'q-accept-change', type: QuestionType.typedAnswer,
        correctAnswer: 'Paris', acceptableAnswers: ['paris'],
      );
      final q2 = _question(
        id: 'q-accept-change', type: QuestionType.typedAnswer,
        correctAnswer: 'Paris', acceptableAnswers: ['PARIS', 'City of Light'],
      );

      expect(service.validateAnswerForQuestion(q1, 'paris').isCorrect, isTrue);
      expect(service.validateAnswerForQuestion(q2, 'PARIS').isCorrect, isTrue);
    });

    test('validates single choice answer', () {
      final question = _question(
        id: 'q-sc',
        type: QuestionType.singleChoice,
        correctAnswer: 'Option A',
      );

      final result = service.validateAnswerForQuestion(question, 'Option A');
      expect(result.isCorrect, isTrue);
    });

    test('validates multi choice answer', () {
      final question = _question(
        id: 'q-mc',
        type: QuestionType.multiChoice,
        correctAnswer: 'A,B',
      );

      final result = service.validateAnswerForQuestion(question, 'A,B');
      expect(result.isCorrect, isTrue);
    });

    test('multi-select practice encoding grades fully correct selection', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'A,B');
      final result = service.validateWithMarkscheme(
        'A||B',
        QuestionType.multiChoice,
        markscheme,
      );
      expect(result.isCorrect, isTrue);
    });

    test('multi-select practice encoding grades partial selection incorrect', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'A,B');
      final result = service.validateWithMarkscheme(
        'A',
        QuestionType.multiChoice,
        markscheme,
      );
      expect(result.isCorrect, isFalse);
    });

    test('multi-select practice encoding is order insensitive', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'A,B');
      final result = service.validateWithMarkscheme(
        'B||A',
        QuestionType.multiChoice,
        markscheme,
      );
      expect(result.isCorrect, isTrue);
    });

    test('multi-select answer containing the separator grades exactly', () {
      final markscheme = Markscheme(
        questionId: 'q1',
        correctAnswer: MultiAnswerCodec.encode(['A, B', 'C']),
      );
      final exact = service.validateWithMarkscheme(
        MultiAnswerCodec.encode(['C', 'A, B']),
        QuestionType.multiChoice,
        markscheme,
      );
      expect(exact.isCorrect, isTrue);

      // Selecting 'A' and 'B' separately must not pass for the one option
      // 'A, B' - the ambiguity that a plain separator split silently allowed.
      final ambiguous = service.validateWithMarkscheme(
        MultiAnswerCodec.encode(['A', 'B', 'C']),
        QuestionType.multiChoice,
        markscheme,
      );
      expect(ambiguous.isCorrect, isFalse);
    });

    test('multi-select empty markscheme key never grades correct', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = service.validateWithMarkscheme(
        '',
        QuestionType.multiChoice,
        markscheme,
      );
      expect(result.isCorrect, isFalse);
    });

    test('correct single-choice answer without markscheme explanation shows correct message (#1050)', () {
      final question = _question(
        id: 'q-sc-correct-msg',
        type: QuestionType.singleChoice,
        correctAnswer: 'Option A',
      );

      final result = service.validateAnswerForQuestion(question, 'option a');
      expect(result.isCorrect, isTrue);
      expect(result.explanation, ValidationMessages.english.correct);
      expect(result.explanation, isNot(contains('Incorrect')));
    });

    test('incorrect single-choice answer without markscheme explanation shows incorrect message (#1050)', () {
      final question = _question(
        id: 'q-sc-wrong-msg',
        type: QuestionType.singleChoice,
        correctAnswer: 'Option A',
      );

      final result = service.validateAnswerForQuestion(question, 'Option B');
      expect(result.isCorrect, isFalse);
      expect(result.explanation, ValidationMessages.english.incorrect);
    });

    test('correct multi-choice answer without markscheme explanation shows correct message (#1050)', () {
      final question = _question(
        id: 'q-mc-correct-msg',
        type: QuestionType.multiChoice,
        correctAnswer: 'A,B',
      );

      final result = service.validateAnswerForQuestion(question, 'B,A');
      expect(result.isCorrect, isTrue);
      expect(result.explanation, ValidationMessages.english.correct);
      expect(result.explanation, isNot(contains('incorrect')));
    });

    test('incorrect multi-choice answer without markscheme explanation shows some-incorrect message (#1050)', () {
      final question = _question(
        id: 'q-mc-wrong-msg',
        type: QuestionType.multiChoice,
        correctAnswer: 'A,B',
      );

      final result = service.validateAnswerForQuestion(question, 'A');
      expect(result.isCorrect, isFalse);
      expect(result.explanation, ValidationMessages.english.someAnswersIncorrect(''));
    });

    test('returns incorrect for canvas drawing answer via validateAnswerForQuestion (string input is not valid canvas data)', () {
      final question = _question(
        id: 'q-canvas',
        type: QuestionType.canvas,
        correctAnswer: 'Drawing submitted',
      );

      final result = service.validateAnswerForQuestion(question, 'Drawing submitted');
      expect(result.isCorrect, isFalse);
    });

    test('validateEssayAnswer gibberish over 50 chars NOT auto-corrected', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'mitochondria powerhouse cell');
      // This used to pass because the bug marked anything >50 chars as correct
      final gibberish = 'xyz abc def ghi jkl mno pqr stu vwx yz1 234 567 890 abc';
      final result = service.validateWithMarkscheme(gibberish, QuestionType.essay, markscheme);
      expect(result.isCorrect, isFalse);
    });

    test('accepts answers from acceptable answers list', () {
      final question = _question(
        id: 'q-accept',
        type: QuestionType.typedAnswer,
        correctAnswer: 'Paris',
        acceptableAnswers: ['paris', 'PARIS', 'city of light'],
      );

      final result = service.validateAnswerForQuestion(question, 'paris');
      expect(result.isCorrect, isTrue);
    });

    test('validates math expression answer', () {
      final question = _question(
        id: 'q-math',
        type: QuestionType.mathExpression,
        correctAnswer: 'x=2',
      );

      final result = service.validateAnswerForQuestion(question, 'x=2');
      expect(result.isCorrect, isTrue);
    });

    test('validateWithMarkscheme returns correct for exact match', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'Berlin');
      final result = service.validateWithMarkscheme('Berlin', QuestionType.typedAnswer, markscheme);
      expect(result.isCorrect, isTrue);
    });

    test('validateWithMarkscheme returns incorrect for null markscheme', () {
      final result = service.validateWithMarkscheme('answer', QuestionType.typedAnswer, null);
      expect(result.isCorrect, isFalse);
    });

    test('validateWithMarkscheme returns correct for acceptable answer', () {
      final markscheme = Markscheme(
        questionId: 'q1', correctAnswer: 'Berlin',
        acceptableAnswers: ['berlin', 'germany capital'],
      );
      final result = service.validateWithMarkscheme('berlin', QuestionType.typedAnswer, markscheme);
      expect(result.isCorrect, isTrue);
    });

    test('validateWithEvaluation exact match returns correct', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: '42',
      );
      final result = service.validateWithEvaluation(evaluation, '42');
      expect(result.isCorrect, isTrue);
      expect(result.score, 1.0);
    });

    test('validateWithEvaluation mismatch returns incorrect', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'Paris',
        explanation: 'Capital of France',
      );
      final result = service.validateWithEvaluation(evaluation, 'London');
      expect(result.isCorrect, isFalse);
      expect(result.feedback, contains('Incorrect'));
    });

    test('validateWithEvaluation fuzzy match exact answer returns correct', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'photosynthesis',
        evaluationType: EvaluationType.fuzzyMatch,
      );
      final result = service.validateWithEvaluation(evaluation, 'photosynthesis');
      expect(result.isCorrect, isTrue);
    });

    test('validateWithEvaluation step based match', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'steps',
        evaluationType: EvaluationType.stepBased,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'step1', points: 1.0),
          EvaluationStep(stepNumber: '2', requiredAnswer: 'step2', points: 1.0),
        ],
      );
      final result = service.validateWithEvaluation(evaluation, 'my answer has step1 and step2');
      expect(result.isCorrect, isTrue);
    });

    test('validateWithEvaluation step based fully matched scores full non-uniform points', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'steps',
        evaluationType: EvaluationType.stepBased,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'a', points: 2.0),
          EvaluationStep(stepNumber: '2', requiredAnswer: 'b', points: 5.0),
        ],
      );
      final result = service.validateWithEvaluation(evaluation, 'a b');
      expect(result.isCorrect, isTrue);
      expect(result.score, closeTo(7.0, 1e-9));
    });

    test('validateWithEvaluation step based partial match scores proportional points', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'steps',
        evaluationType: EvaluationType.stepBased,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'a', points: 2.0),
          EvaluationStep(stepNumber: '2', requiredAnswer: 'b', points: 5.0),
        ],
      );
      final result = service.validateWithEvaluation(evaluation, 'only a here');
      expect(result.isCorrect, isFalse);
      // Only step 'a' (2 points) matched: score is the sum of matched
      // step points, not a step-count ratio of the total.
      expect(result.score, closeTo(2.0, 1e-9));
    });

    test('validateWithEvaluation stepBased scales matched points to maxPoints', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'steps',
        evaluationType: EvaluationType.stepBased,
        maxPoints: 10.0,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'a', points: 2.0),
          EvaluationStep(stepNumber: '2', requiredAnswer: 'b', points: 5.0),
        ],
      );
      // Only the 5-point step matched: 5/7 * 10.
      final partial = service.validateWithEvaluation(evaluation, 'only b here');
      expect(partial.isCorrect, isFalse);
      expect(partial.score, closeTo(5.0 / 7.0 * 10.0, 1e-9));

      final full = service.validateWithEvaluation(evaluation, 'a b');
      expect(full.isCorrect, isTrue);
      expect(full.score, closeTo(10.0, 1e-9));
    });

    test('validateWithEvaluation stepBased exact answer without steps is not correct with score 0', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'steps',
        evaluationType: EvaluationType.stepBased,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'a', points: 2.0),
          EvaluationStep(stepNumber: '2', requiredAnswer: 'b', points: 5.0),
        ],
      );
      final result = service.validateWithEvaluation(evaluation, 'steps');
      // isCorrect and score must not contradict: no steps matched means
      // neither full correctness nor a fabricated full score.
      expect(result.isCorrect, isFalse);
      expect(result.score, 0.0);
    });

    test('validateWithEvaluation non-stepBased with steps keeps match score', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: '42',
        evaluationType: EvaluationType.exactMatch,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'step1', points: 2.0),
          EvaluationStep(stepNumber: '2', requiredAnswer: 'step2', points: 5.0),
        ],
      );
      // Exact match contains no step keywords, but step scoring must not
      // override the match result for a non-stepBased evaluation.
      final result = service.validateWithEvaluation(evaluation, '42');
      expect(result.isCorrect, isTrue);
      expect(result.score, 1.0);
      expect(result.feedback, isNot(contains('steps')));
    });

    test('validateWithEvaluation non-stepBased mismatch with steps scores 0', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: '42',
        evaluationType: EvaluationType.exactMatch,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'step1', points: 2.0),
        ],
      );
      final result = service.validateWithEvaluation(evaluation, 'has step1 but wrong');
      expect(result.isCorrect, isFalse);
      expect(result.score, 0.0);
    });

    test('validateWithEvaluation partialMatch awards proportional partial credit', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'the quick brown fox',
        evaluationType: EvaluationType.partialMatch,
        maxPoints: 4.0,
      );
      // 2 of 4 correct words present: partial credit, not full correctness.
      final partial = service.validateWithEvaluation(evaluation, 'quick fox');
      expect(partial.isCorrect, isFalse);
      expect(partial.score, closeTo(2.0, 1e-9));

      // All correct words present (with extra words): full match.
      final full = service.validateWithEvaluation(evaluation, 'the quick brown fox jumps');
      expect(full.isCorrect, isTrue);
      expect(full.score, 4.0);

      final none = service.validateWithEvaluation(evaluation, 'quantum physics');
      expect(none.isCorrect, isFalse);
      expect(none.score, 0.0);
    });

    test('validateWithEvaluation with acceptable answer match', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'Paris',
        acceptableAnswers: ['paris', 'PARIS'],
        evaluationType: EvaluationType.acceptableMatch,
      );
      final result = service.validateWithEvaluation(evaluation, 'PARIS');
      expect(result.isCorrect, isTrue);
    });

    test('validateAnswer returns correct result via validate method', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'correct');
      final result = service.validateAnswer('correct', QuestionType.typedAnswer, 'q1', markscheme);
      expect(result.isCorrect, isTrue);
    });

    test('generates unique signature for different correct answers', () {
      final service2 = AnswerValidationService(messages: ValidationMessages.english);
      final q1 = _question(id: 'q1', type: QuestionType.typedAnswer, correctAnswer: 'Answer A');
      final q2 = _question(id: 'q2', type: QuestionType.typedAnswer, correctAnswer: 'Answer B');
      final r1 = service2.validateAnswerForQuestion(q1, 'Answer A');
      final r2 = service2.validateAnswerForQuestion(q2, 'Answer B');
      expect(r1.isCorrect, isTrue);
      expect(r2.isCorrect, isTrue);
    });

    test('uses default explanation when question explanation is null', () {
      final question = _question(id: 'no-explanation', type: QuestionType.typedAnswer, correctAnswer: 'Answer');
      final correctResult = service.validateAnswerForQuestion(question, 'answer');
      final wrongResult = service.validateAnswerForQuestion(question, 'wrong');
      expect(correctResult.explanation, 'Correct!');
      expect(wrongResult.explanation, 'Incorrect.');
    });

    test('handles empty options list', () {
      final question = _question(id: 'empty-options', type: QuestionType.typedAnswer, correctAnswer: 'Correct');
      expect(service.validateAnswerForQuestion(question, 'Correct').isCorrect, isTrue);
      expect(service.validateAnswerForQuestion(question, 'wrong').isCorrect, isFalse);
    });

    test('handles null markscheme in question', () {
      final question = Question(
        id: 'null-markscheme', text: 'Q', type: QuestionType.typedAnswer,
        subjectId: 's1', topicId: 't1', markscheme: null,
        createdAt: DateTime.now(), updatedAt: DateTime.now(),
      );
      final result = service.validateAnswerForQuestion(question, 'anything');
      expect(result.isCorrect, isFalse);
    });

    test('handles empty string markscheme', () {
      final question = _question(id: 'empty-ms', type: QuestionType.typedAnswer, correctAnswer: '');
      final result = service.validateAnswerForQuestion(question, 'answer');
      expect(result.isCorrect, isFalse);
    });

    test('handles whitespace-only answer', () {
      final question = _question(id: 'ws', type: QuestionType.typedAnswer, correctAnswer: 'correct');
      final result = service.validateAnswerForQuestion(question, '   ');
      expect(result.isCorrect, isFalse);
    });

    test('handles very long answer', () {
      final question = _question(id: 'long', type: QuestionType.typedAnswer, correctAnswer: 'answer');
      final result = service.validateAnswerForQuestion(question, 'a' * 1000);
      expect(result.isCorrect, isFalse);
    });

    test('handles special characters in markscheme', () {
      final question = _question(id: 'special', type: QuestionType.typedAnswer, correctAnswer: 'Test <>&"\'123');
      expect(service.validateAnswerForQuestion(question, 'test <>&"\'123').isCorrect, isTrue);
    });

    test('validates multiple questions in sequence correctly', () {
      final questions = [
        _question(id: 'seq-1', type: QuestionType.typedAnswer, correctAnswer: 'Answer 1'),
      ];
      questions.add(_question(id: 'seq-2', type: QuestionType.singleChoice, correctAnswer: 'A'));
      questions.add(_question(id: 'seq-3', type: QuestionType.multiChoice, correctAnswer: 'A,B'));

      expect(service.validateAnswerForQuestion(questions[0], 'answer 1').isCorrect, isTrue);
      expect(service.validateAnswerForQuestion(questions[1], 'A').isCorrect, isTrue);
      expect(service.validateAnswerForQuestion(questions[2], 'A,B').isCorrect, isTrue);
    });

    test('validates step by step answer with steps', () {
      final question = Question(
        id: 'q-steps',
        text: 'Steps',
        type: QuestionType.stepByStep,
        subjectId: 's1',
        topicId: 't1',
        markscheme: Markscheme(
          questionId: 'q-steps',
          correctAnswer: 'answer',
          steps: [
            MarkSchemeStep(stepNumber: '1', requiredAnswer: 'step1', points: 1.0),
          ],
        ),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final result = service.validateAnswerForQuestion(question, 'no steps here');
      expect(result.isCorrect, isFalse);
    });

    test('validateMCQAnswer multi-choice partial match returns incorrect', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'A,B,C');
      final result = service.validateWithMarkscheme('A,B', QuestionType.multiChoice, markscheme);
      expect(result.isCorrect, isFalse);
    });

    test('validateMCQAnswer multi-choice exact match with different order', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'A,B');
      final result = service.validateWithMarkscheme('B,A', QuestionType.multiChoice, markscheme);
      expect(result.isCorrect, isTrue);
    });

    test('validateMathExpression normalizes spaces', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'x=2');
      final result = service.validateWithMarkscheme('x = 2', QuestionType.mathExpression, markscheme);
      expect(result.isCorrect, isTrue);
    });

    test('validateMathExpression ignores case differences', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'X*2=4');
      final result = service.validateWithMarkscheme('x*2=4', QuestionType.mathExpression, markscheme);
      expect(result.isCorrect, isTrue);
    });

    test('validateMathExpression detects different expressions', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'x+2=4');
      final result = service.validateWithMarkscheme('x*2=4', QuestionType.mathExpression, markscheme);
      expect(result.isCorrect, isFalse);
    });

    test('validateMathExpression returns incorrect for wrong answer', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'x=2');
      final result = service.validateWithMarkscheme('x=3', QuestionType.mathExpression, markscheme);
      expect(result.isCorrect, isFalse);
    });

    test('validateMathExpression returns incorrect when markscheme is null', () {
      final result = service.validateWithMarkscheme('x=2', QuestionType.mathExpression, null);
      expect(result.isCorrect, isFalse);
    });

    test('validateEssayAnswer empty answer returns incorrect', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = service.validateWithMarkscheme('', QuestionType.essay, markscheme);
      expect(result.isCorrect, isFalse);
    });

    test('validateEssayAnswer empty markscheme correctAnswer flags manual review', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = service.validateWithMarkscheme('Some substantive content here', QuestionType.essay, markscheme);
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('special handling'));
    });

    test('validateEssayAnswer gibberish not auto-corrected by length', () {
      // The critical bug: gibberish over 50 chars should NOT be marked correct
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'photosynthesis is essential');
      final gibberish = 'asdf jkl; zxcv qwerty uiop asdf ghjkl zxcvbnm qwer tyui';
      final result = service.validateWithMarkscheme(gibberish, QuestionType.essay, markscheme);
      expect(result.isCorrect, isFalse);
    });

    test('validateEssayAnswer matching keywords returns correct', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'mitochondria is the powerhouse of the cell');
      final answer = 'Mitochondria are cellular powerhouses responsible for energy production';
      final result = service.validateWithMarkscheme(answer, QuestionType.essay, markscheme);
      expect(result.isCorrect, isTrue);
    });

    test('validateEssayAnswer completely unrelated returns incorrect', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'the capital of France is Paris');
      final answer = 'quantum mechanics describes subatomic particle behavior';
      final result = service.validateWithMarkscheme(answer, QuestionType.essay, markscheme);
      expect(result.isCorrect, isFalse);
    });

    test('validateEssayAnswer short but relevant answer returns incorrect if no keyword overlap', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'the mitochondria produces ATP through oxidative phosphorylation');
      final shortAnswer = 'cell respiration';
      final result = service.validateWithMarkscheme(shortAnswer, QuestionType.essay, markscheme);
      expect(result.isCorrect, false);
    });

    test('validateCanvasDrawing with non-empty valid data returns correct', () {
      final canvasData = [{'x': 10.0, 'y': 20.0}];
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateCanvasDrawing(canvasData, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isTrue);
    });

    test('validateCanvasDrawing with empty data returns incorrect', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateCanvasDrawing([], markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
    });

    test('validateCanvasDrawing with empty map returns incorrect', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateCanvasDrawing([{}], markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
    });

    test('validateStepByStep with markscheme checks all steps', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '', steps: [
        MarkSchemeStep(stepNumber: '1', requiredAnswer: 'step1', points: 1.0),
        MarkSchemeStep(stepNumber: '2', requiredAnswer: 'step2', points: 1.0),
      ]);
      final result = QuestionAnswerValidator.validateStepByStep('includes step1 and step2', markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isTrue);
    });

    test('validateStepByStep with missing steps returns incorrect', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '', steps: [
        MarkSchemeStep(stepNumber: '1', requiredAnswer: 'step1', points: 1.0),
        MarkSchemeStep(stepNumber: '2', requiredAnswer: 'step2', points: 1.0),
      ]);
      final result = QuestionAnswerValidator.validateStepByStep('only step1', markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
    });

    test('validateStepByStep with null markscheme returns incorrect', () {
      final result = QuestionAnswerValidator.validateStepByStep('answer', null, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
    });

    test('validateWithEvaluation with correctLabel shows correct label', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: '42',
      );
      final result = service.validateWithEvaluation(evaluation, '42', correctLabel: 'Perfect!');
      expect(result.feedback, 'Perfect!');
    });

    test('validateWithEvaluation with incorrectPrefix shows prefixed message', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'Paris',
        explanation: 'Capital city',
      );
      final result = service.validateWithEvaluation(evaluation, 'London', incorrectPrefix: 'Wrong.');
      expect(result.feedback, 'Wrong. Capital city');
    });

    test('validateWithEvaluation no explanation uses correctAnswerIs format', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'Paris',
      );
      final result = service.validateWithEvaluation(evaluation, 'London');
      expect(result.feedback, contains('Paris'));
    });

    test('validateWithEvaluation stepBased with steps scores correctly', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'answer',
        evaluationType: EvaluationType.stepBased,
        steps: [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'step1', points: 1.0),
          EvaluationStep(stepNumber: '2', requiredAnswer: 'step2', points: 2.0),
        ],
      );
      final result = service.validateWithEvaluation(evaluation, 'has step2 but not step1');
      expect(result.score, greaterThan(0.0));
    });

    test('validateWithEvaluation with acceptable answer match via acceptableAnswers', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'Red',
        acceptableAnswers: ['blue', 'green'],
        evaluationType: EvaluationType.acceptableMatch,
      );
      final result = service.validateWithEvaluation(evaluation, 'blue');
      expect(result.isCorrect, isTrue);
    });

    test('validateWithEvaluation fuzzy match similar answer', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'the quick brown fox',
        evaluationType: EvaluationType.fuzzyMatch,
      );
      final result = service.validateWithEvaluation(evaluation, 'the quick brown fox jumps over');
      expect(result.isCorrect, isTrue);
    });

    test('validateWithEvaluation fuzzy match dissimilar answer', () {
      final evaluation = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'mitosis cell division',
        evaluationType: EvaluationType.fuzzyMatch,
      );
      final result = service.validateWithEvaluation(evaluation, 'quantum physics');
      expect(result.isCorrect, isFalse);
    });

    test('graphDrawing question type returns incorrect for empty answer', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('', QuestionType.graphDrawing, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('No drawing'));
    });

    test('graphDrawing question type returns incorrect for invalid base64', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('not-base64', QuestionType.graphDrawing, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('Invalid drawing'));
    });

    test('canvas question type validates a decoded drawing payload', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final payload = base64Encode(utf8.encode(jsonEncode([
        {'x': 10.0, 'y': 20.0},
        {'x': 15.0, 'y': 25.0},
      ])));
      final result = QuestionAnswerValidator.validateStatic(payload, QuestionType.canvas, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isTrue);
      expect(result.explanation, contains('Drawing detected'));
    });

    test('canvas question type returns incorrect for empty answer', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('', QuestionType.canvas, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('No drawing'));
    });

    test('canvas question type returns incorrect for invalid base64', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('not-base64', QuestionType.canvas, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('Invalid drawing'));
    });

    test('canvas question type returns incorrect for empty decoded payload', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final payload = base64Encode(utf8.encode('[]'));
      final result = QuestionAnswerValidator.validateStatic(payload, QuestionType.canvas, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('No drawing'));
    });

    test('canvas question type returns incorrect for malformed payload elements', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final payload = base64Encode(utf8.encode(jsonEncode(['not-a-point-map'])));
      final result = QuestionAnswerValidator.validateStatic(payload, QuestionType.canvas, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.explanation, contains('Invalid drawing'));
    });

    test('canvas answer with valid drawing payload grades correct via validateAnswerForQuestion', () {
      final question = _question(
        id: 'q-canvas-payload',
        type: QuestionType.canvas,
        correctAnswer: '',
      );
      final payload = base64Encode(utf8.encode(jsonEncode([
        {'x': 1.0, 'y': 2.0},
        {'x': 3.0, 'y': 4.0},
      ])));
      final result = service.validateAnswerForQuestion(question, payload);
      expect(result.isCorrect, isTrue);
      expect(result.explanation, contains('Drawing detected'));
    });

    test('canvas question with PNG image payload is recognised as a valid drawing', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final png = base64Encode([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG signature
        1, 2, 3, 4, 5, 6, // dummy image bytes
      ]);
      final result = QuestionAnswerValidator.validateStatic(png, QuestionType.canvas, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isTrue);
      expect(result.explanation, contains('Drawing detected'));
    });

    test('canvas question with JPEG image payload is recognised as a valid drawing', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final jpeg = base64Encode([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final result = QuestionAnswerValidator.validateStatic(jpeg, QuestionType.canvas, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isTrue);
      expect(result.explanation, contains('Drawing detected'));
    });

    test('graphDrawing question with PNG image payload needs manual review, not auto-correct', () {
      // Regression (#2420): the sync stub marked any decodable drawing
      // correct. It cannot judge the drawing, so it must defer to the
      // LLM evaluator instead.
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final png = base64Encode([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        1, 2, 3, 4, 5, 6,
      ]);
      final result = QuestionAnswerValidator.validateStatic(png, QuestionType.graphDrawing, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.needsManualReview, isTrue);
      expect(result.explanation, contains('special handling'));
    });

    test('fileUpload question type returns incorrect for empty answer', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('', QuestionType.fileUpload, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
    });

    test('fileUpload question type needs manual review instead of grading the file name', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'notes.pdf');
      final result = QuestionAnswerValidator.validateStatic('notes.pdf||/tmp/notes.pdf', QuestionType.fileUpload, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.needsManualReview, isTrue);
      expect(result.explanation, contains('special handling'));
    });

    test('fileUpload question type flags manual review when no markscheme comparison possible', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('notes.pdf||/tmp/notes.pdf', QuestionType.fileUpload, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.needsManualReview, isTrue);
      expect(result.explanation, contains('special handling'));
    });

    test('audioRecording question type returns incorrect for empty answer', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('', QuestionType.audioRecording, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
    });

    test('audioRecording question type needs manual review instead of comparing the file path', () {
      // Regression (#2420): the answer is a temp file path; a path that
      // happened to contain the expected answer was graded correct.
      // The spoken content must be transcribed by the evaluator.
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: 'recording_123.m4a');
      final result = QuestionAnswerValidator.validateStatic('/tmp/recording_123.m4a', QuestionType.audioRecording, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.needsManualReview, isTrue);
      expect(result.explanation, contains('special handling'));
    });

    test('audioRecording question type flags manual review when no markscheme comparison possible', () {
      final markscheme = Markscheme(questionId: 'q1', correctAnswer: '');
      final result = QuestionAnswerValidator.validateStatic('/tmp/recording_123.m4a', QuestionType.audioRecording, markscheme, messages: ValidationMessages.english);
      expect(result.isCorrect, isFalse);
      expect(result.needsManualReview, isTrue);
      expect(result.explanation, contains('special handling'));
    });

    test('validateWithMarkscheme multiChoice with null markscheme returns incorrect', () {
      final result = service.validateWithMarkscheme('A', QuestionType.multiChoice, null);
      expect(result.isCorrect, isFalse);
    });

    test('custom messages used when provided', () {
      final customMessages = ValidationMessages(
        markschemeUnavailable: 'Custom MS unavailable',
        pleaseProvideAnswer: 'Custom provide answer',
        correct: 'Custom correct!',
        incorrect: 'Custom incorrect.',
        answerTooShort: 'Custom too short',
        goodResponseLength: 'Custom good length',
        answerTooShortForCredit: 'Custom too short for credit',
        noDrawingDetected: 'Custom no drawing',
        invalidDrawingData: 'Custom invalid drawing',
        drawingDetected: 'Custom drawing detected',
        allStepsIdentified: 'Custom all steps identified',
        specialHandlingRequired: 'Custom special handling',
      );
      final serviceWithMessages = AnswerValidationService(messages: customMessages);
      final question = _question(id: 'q-msgs', type: QuestionType.typedAnswer, correctAnswer: 'Answer');
      final result = serviceWithMessages.validateAnswerForQuestion(question, 'wrong');
      expect(result.explanation, 'Custom incorrect.');
    });
  });

  group('ValidationMessages', () {
    test('english defaults are pre-defined', () {
      expect(ValidationMessages.english.correct, 'Correct!');
      expect(ValidationMessages.english.incorrect, 'Incorrect.');
      expect(ValidationMessages.english.markschemeUnavailable, 'No markscheme available');
    });

    test('someAnswersIncorrect with empty explanation returns fallback', () {
      expect(ValidationMessages.english.someAnswersIncorrect(''), 'Some answers are incorrect');
    });

    test('someAnswersIncorrect with non-empty explanation returns explanation', () {
      expect(ValidationMessages.english.someAnswersIncorrect('Custom msg'), 'Custom msg');
    });

    test('correctAnswerIs formats correctly', () {
      expect(ValidationMessages.english.correctAnswerIs('42'), 'The correct answer is: 42');
    });

    test('allStepsFormat formats correctly', () {
      expect(ValidationMessages.english.allStepsFormat(3), 'All 3 steps identified correctly!');
    });

    test('partialStepsFormat formats correctly', () {
      expect(
        ValidationMessages.english.partialStepsFormat(2, 5, 'step3, step4'),
        'Identified 2 of 5 steps. Missing: step3, step4',
      );
    });

    test('noStepsFormat formats correctly', () {
      expect(
        ValidationMessages.english.noStepsFormat('step1, step2'),
        'No required steps found in your answer. Key steps to include: step1, step2',
      );
    });

    test('allRequiredStepsMissing returns fallback', () {
      expect(ValidationMessages.english.allRequiredStepsMissing(), 'Some required steps missing');
    });

    test('default constructor provides empty strings', () {
      const msgs = ValidationMessages();
      expect(msgs.correct, '');
      expect(msgs.incorrect, '');
      expect(msgs.markschemeUnavailable, '');
    });
  });

  group('canvas recognition to validation wiring', () {
    late AnswerValidationService service;

    setUp(() {
      service = AnswerValidationService(messages: ValidationMessages.english);
    });

    test('validateRecognizedAnswer routes recognized text through typed validation', () {
      final question = _question(
        id: 'canvas-typed',
        type: QuestionType.canvas,
        correctAnswer: 'Paris',
      );

      final result = service.validateRecognizedAnswer(question, 'paris');

      expect(result.isCorrect, isTrue);
    });

    test('validateRecognizedAnswer flags text that does not match the markscheme', () {
      final question = _question(
        id: 'canvas-hw-wrong',
        type: QuestionType.canvas,
        correctAnswer: 'mitosis',
      );

      final result = service.validateRecognizedAnswer(question, 'meiosis');

      expect(result.isCorrect, isFalse);
    });

    test('recognizes handwriting strokes then validates the recognized text', () {
      final recognition = HandwritingRecognitionService();
      final verticalStroke = Stroke(
        points: [
          DrawingPoint(point: const Offset(100, 100)),
          DrawingPoint(point: const Offset(100, 200)),
          DrawingPoint(point: const Offset(100, 300)),
        ],
        tool: DrawingTool.freehand,
      );
      final recognized = recognition.recognizeStrokes(
        [verticalStroke],
        RecognitionMode.text,
      );
      recognition.dispose();

      final question = _question(
        id: 'canvas-hw',
        type: QuestionType.canvas,
        correctAnswer: recognized.recognizedText,
      );

      final result = service.validateRecognizedAnswer(question, recognized.recognizedText);

      expect(recognized.recognizedText, isNotEmpty);
      expect(result.isCorrect, isTrue);
    });

    test('isImageData detects PNG and JPEG signatures', () {
      final png = base64Encode(
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3],
      );
      final jpeg = base64Encode([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      final text = base64Encode(utf8.encode('3x + 2'));

      expect(service.isImageData(png), isTrue);
      expect(service.isImageData(jpeg), isTrue);
      expect(service.isImageData(text), isFalse);
      expect(service.isImageData(''), isFalse);
    });
  });

  group('AnswerValidationService - rich evaluation', () {
    Question buildRichQuestion(QuestionType type) => Question(
          id: 'q-rich',
          text: 'Rich',
          type: type,
          subjectId: 'subject-a',
          topicId: 'topic-a',
          markscheme: Markscheme(questionId: 'q-rich', correctAnswer: 'expected'),
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

    test('evaluateRichAnswer returns failure for non-rich question type', () async {
      final service = AnswerValidationService(messages: ValidationMessages.english);
      final result = await service.evaluateRichAnswer(
        buildRichQuestion(QuestionType.typedAnswer),
        'answer',
      );
      expect(result.isFailure, isTrue);
    });

    test('evaluateRichAnswer flags manual review when no evaluator configured', () async {
      final service = AnswerValidationService(messages: ValidationMessages.english);
      final result = await service.evaluateRichAnswer(
        buildRichQuestion(QuestionType.graphDrawing),
        'data',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('evaluateRichAnswer delegates to evaluator when available', () async {
      final evaluator = _FakeLlmAnswerEvaluator();
      evaluator.nextResult = const EvaluationResult(
        isCorrect: true,
        score: 0.8,
        feedback: 'Correct',
      );
      final service = AnswerValidationService(
        messages: ValidationMessages.english,
        evaluator: evaluator,
      );
      final result = await service.evaluateRichAnswer(
        buildRichQuestion(QuestionType.graphDrawing),
        'data',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('evaluateRichAnswer flags manual review when evaluator fails', () async {
      final evaluator = _FakeLlmAnswerEvaluator();
      evaluator.shouldFail = true;
      final service = AnswerValidationService(
        messages: ValidationMessages.english,
        evaluator: evaluator,
      );
      final result = await service.evaluateRichAnswer(
        buildRichQuestion(QuestionType.fileUpload),
        'data',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
    });

    test('evaluateRichAnswer grades a drawing correct only when the evaluator says so', () async {
      final evaluator = _FakeLlmAnswerEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: true,
          score: 1.0,
          feedback: 'Matches y=2x',
        );
      final service = AnswerValidationService(
        messages: ValidationMessages.english,
        evaluator: evaluator,
      );
      final result = await service.evaluateRichAnswer(
        buildRichQuestion(QuestionType.graphDrawing),
        'drawing-payload',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(evaluator.graphCalls, 1);
      expect(evaluator.lastDrawing, 'drawing-payload');
    });

    test('evaluateRichAnswer never grades an incorrect drawing correct', () async {
      final evaluator = _FakeLlmAnswerEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: false,
          score: 0.0,
          feedback: 'Wrong graph shape',
        );
      final service = AnswerValidationService(
        messages: ValidationMessages.english,
        evaluator: evaluator,
      );
      final result = await service.evaluateRichAnswer(
        buildRichQuestion(QuestionType.graphDrawing),
        'drawing-payload',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(evaluator.graphCalls, 1);
    });

    test('evaluateRichAnswer routes audio to the evaluator instead of grading the path', () async {
      // The path itself contains the expected answer text; the verdict
      // must still come from the evaluator (which transcribes the audio
      // content), here scripted incorrect.
      final evaluator = _FakeLlmAnswerEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: false,
          score: 0.0,
          feedback: 'Transcript does not match',
        );
      final service = AnswerValidationService(
        messages: ValidationMessages.english,
        evaluator: evaluator,
      );
      final result = await service.evaluateRichAnswer(
        buildRichQuestion(QuestionType.audioRecording),
        '/tmp/expected.m4a',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(evaluator.audioCalls, 1);
      expect(evaluator.lastAudioData, '/tmp/expected.m4a');
      expect(evaluator.graphCalls, 0);
      expect(evaluator.fileCalls, 0);
    });
  });
}
