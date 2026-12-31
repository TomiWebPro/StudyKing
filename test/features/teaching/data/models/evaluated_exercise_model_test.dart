import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/mastery_thresholds.dart';
import 'package:studyking/features/teaching/data/models/evaluated_exercise_model.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';

void main() {
  group('EvaluatedExercise', () {
    EvaluatedExercise build(double score) => EvaluatedExercise(
          questionText: 'Balance: H2 + O2 -> H2O',
          studentAnswer: '2H2 + O2 -> 2H2O',
          result: EvaluationResult(
            score: score,
            explanation: 'Check stoichiometry.',
            correctAnswer: '2H2 + O2 -> 2H2O',
            options: const ['A', 'B'],
            exerciseType: 'typedAnswer',
          ),
          evaluatedAt: DateTime(2026, 11, 21, 10, 30),
        );

    test('treats answers at or above the in-lesson mastery threshold as correct',
        () {
      expect(build(1.0).isCorrect, isTrue);
      // The constant ConversationManager counts with (#4104).
      const threshold = MasteryThresholds.defaultThreshold;
      expect(build(threshold).isCorrect, isTrue);
      expect(build(threshold - 0.05).isCorrect, isFalse);
      expect(build(0.0).isCorrect, isFalse);
    });

    test('partial credit below the threshold is recorded as incorrect', () {
      // A student who half-answers still needs review; the attempt must not
      // count as mastery.
      final partial = build(0.5);
      expect(partial.isCorrect, isFalse);
      expect(partial.result.score, 0.5);
    });

    test('carries the student answer and evaluation for attempt recording', () {
      final exercise = build(0.9);

      expect(exercise.questionText, isNotEmpty);
      expect(exercise.studentAnswer, '2H2 + O2 -> 2H2O');
      expect(exercise.result.correctAnswer, '2H2 + O2 -> 2H2O');
      expect(exercise.result.options, hasLength(2));
      expect(exercise.evaluatedAt, DateTime(2026, 11, 21, 10, 30));
    });

    test('defaults to evaluable so graded answers keep existing behaviour', () {
      expect(build(0.9).evaluable, isTrue);
      expect(build(0.9).isCorrect, isTrue);
    });

    test('marks evaluator failures as unevaluable without changing the score',
        () {
      final exercise = EvaluatedExercise(
        questionText: 'Balance: H2 + O2 -> H2O',
        studentAnswer: '2H2 + O2 -> 2H2O',
        result: const EvaluationResult(
          score: 0.5,
          explanation: 'Simulated evaluator failure',
        ),
        evaluatedAt: DateTime(2026, 11, 21, 10, 30),
        evaluable: false,
      );

      expect(exercise.evaluable, isFalse);
      expect(exercise.result.score, 0.5);
    });

    test('carries the measured active exercise interval', () {
      final exercise = EvaluatedExercise(
        questionText: 'Balance: H2 + O2 -> H2O',
        studentAnswer: '2H2 + O2 -> 2H2O',
        result: const EvaluationResult(score: 0.9, explanation: 'ok'),
        evaluatedAt: DateTime(2026, 11, 21, 10, 30),
        activeDurationMs: 125000,
      );

      expect(exercise.activeDurationMs, 125000);
    });

    test('leaves an unmeasured interval null instead of inventing one', () {
      // Legacy/restored questions have no pose timestamp; a missing interval
      // must stay missing so lesson end can record it as an absent
      // observation instead of a fabricated equal share of class time.
      expect(build(0.9).activeDurationMs, isNull);
    });

    test('toJson/fromJson round-trips a checkpointed exercise (#3495)', () {
      final exercise = build(0.8);

      final restored = EvaluatedExercise.fromJson(exercise.toJson());

      expect(restored.questionText, exercise.questionText);
      expect(restored.studentAnswer, exercise.studentAnswer);
      expect(restored.result.score, exercise.result.score);
      expect(restored.result.explanation, exercise.result.explanation);
      expect(restored.result.correctAnswer, exercise.result.correctAnswer);
      expect(restored.result.options, exercise.result.options);
      expect(restored.result.exerciseType, exercise.result.exerciseType);
      expect(restored.evaluatedAt, exercise.evaluatedAt);
      expect(restored.evaluable, isTrue);
      expect(restored.isCorrect, exercise.isCorrect);
    });

    test('fromJson preserves the unevaluable marker', () {
      final exercise = EvaluatedExercise(
        questionText: 'q',
        studentAnswer: 'a',
        result: const EvaluationResult(score: 0.5, explanation: 'failure'),
        evaluatedAt: DateTime(2026, 11, 21, 10, 30),
        evaluable: false,
      );

      expect(EvaluatedExercise.fromJson(exercise.toJson()).evaluable, isFalse);
    });

    test('fromJson rejects malformed entries instead of fabricating a grade',
        () {
      // A resumed lesson must skip anything it cannot trust: a missing
      // result and an out-of-range score both throw, so the caller can
      // drop the entry and keep the rest.
      expect(
        () => EvaluatedExercise.fromJson({'studentAnswer': 'x'}),
        throwsFormatException,
      );
      expect(
        () => EvaluatedExercise.fromJson({
          'result': {'score': 85.0, 'explanation': 'percent scale'},
        }),
        throwsFormatException,
      );
    });
  });
}
