import 'package:flutter_test/flutter_test.dart';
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
      expect(build(0.7).isCorrect, isTrue);
      expect(build(0.69).isCorrect, isFalse);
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
  });
}
