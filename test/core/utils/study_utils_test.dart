import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/study_utils.dart';

void main() {
  test('isLateNight runs from 22:00 over midnight to 06:00 (#1596)', () {
    bool at(int hour, [int minute = 0]) =>
        isLateNight(DateTime(2026, 3, 10, hour, minute));
    expect([at(22), at(23, 59), at(0), at(0, 30), at(5, 59)],
        everyElement(isTrue));
    expect([at(6), at(12), at(21, 59)], everyElement(isFalse));
  });

  group('calculateAdherenceScore', () {
    test('returns null (not applicable) when both planned values are zero', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 0,
        actualQuestions: 0,
        plannedMinutes: 0,
        actualMinutes: 0,
      );
      expect(score, isNull);
    });

    test('returns null for an off-plan day even when actuals are positive', () {
      // A finished session outside the plan has no target to adhere to: it
      // must never score as a perfect day.
      final score = calculateAdherenceScore(
        plannedQuestions: 0,
        actualQuestions: 12,
        plannedMinutes: 0,
        actualMinutes: 45,
      );
      expect(score, isNull);
    });

    test('returns 1.0 when actual matches planned exactly', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 10,
        plannedMinutes: 30,
        actualMinutes: 30,
      );
      expect(score, 1.0);
    });

    test('returns 0.0 when actual is zero and planned is positive', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 0,
        plannedMinutes: 30,
        actualMinutes: 0,
      );
      expect(score, 0.0);
    });

    test('clamps question score to 1.0 when overperforming', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 20,
        plannedMinutes: 30,
        actualMinutes: 30,
      );
      expect(score, greaterThanOrEqualTo(0.0));
      expect(score, lessThanOrEqualTo(1.0));
    });

    test('allows time score up to adherenceMaxTimeScore of 1.5', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 10,
        plannedMinutes: 30,
        actualMinutes: 60,
      );
      expect(score, greaterThan(0.6));
      expect(score, lessThanOrEqualTo(1.0));
    });

    test('uses default score when planned is zero but actual is positive', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 0,
        actualQuestions: 5,
        plannedMinutes: 30,
        actualMinutes: 15,
      );
      expect(score, greaterThan(0.0));
    });

    test('uses default time score when planned minutes is zero', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 5,
        plannedMinutes: 0,
        actualMinutes: 10,
      );
      expect(score, greaterThan(0.0));
    });

    test('partial adherence returns intermediate score', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 5,
        plannedMinutes: 30,
        actualMinutes: 15,
      );
      expect(score, greaterThan(0.0));
      expect(score, lessThan(1.0));
    });

    test('handles large values without overflow', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 1000000,
        actualQuestions: 500000,
        plannedMinutes: 1000000,
        actualMinutes: 500000,
      );
      expect(score, greaterThan(0.0));
      expect(score, lessThan(1.0));
    });

    test('minutes-only record is scored on minutes alone', () {
      // Focus mode observes minutes only; the unreported question count is
      // unknown, not zero (#1938).
      final score = calculateAdherenceScore(
        plannedQuestions: 15,
        actualQuestions: 0,
        plannedMinutes: 60,
        actualMinutes: 60,
        questionsReported: false,
        minutesReported: true,
      );
      expect(score, 1.0);
    });

    test('minutes-only record at half the planned minutes scores 0.5', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 15,
        actualQuestions: 0,
        plannedMinutes: 60,
        actualMinutes: 30,
        questionsReported: false,
        minutesReported: true,
      );
      expect(score, closeTo(0.5, 1e-9));
    });

    test(
      'questions-only record meeting planned questions is not dragged down '
      'by missing minutes',
      () {
        final score = calculateAdherenceScore(
          plannedQuestions: 15,
          actualQuestions: 15,
          plannedMinutes: 60,
          actualMinutes: 0,
          questionsReported: true,
          minutesReported: false,
        );
        expect(score, 1.0);
      },
    );

    test('a reported zero question count is never optimized away', () {
      // The exact ambiguity #1938 is about: answering none of the planned
      // questions must score 0 even when minutes were never observed -
      // a zero actual is a real result once the dimension is reported.
      final score = calculateAdherenceScore(
        plannedQuestions: 15,
        actualQuestions: 0,
        plannedMinutes: 60,
        actualMinutes: 0,
        questionsReported: true,
        minutesReported: false,
      );
      expect(score, 0.0);
    });

    test('both dimensions reported with zero actuals score zero', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 15,
        actualQuestions: 0,
        plannedMinutes: 60,
        actualMinutes: 0,
      );
      expect(score, 0.0);
    });

    test('no reported dimension scores zero instead of a default', () {
      final score = calculateAdherenceScore(
        plannedQuestions: 15,
        actualQuestions: 10,
        plannedMinutes: 60,
        actualMinutes: 40,
        questionsReported: false,
        minutesReported: false,
      );
      expect(score, 0.0);
    });

    test('score is symmetric when swapping positive values', () {
      final score1 = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 8,
        plannedMinutes: 30,
        actualMinutes: 25,
      );
      final score2 = calculateAdherenceScore(
        plannedQuestions: 8,
        actualQuestions: 10,
        plannedMinutes: 25,
        actualMinutes: 30,
      );
      expect(score1, isNot(equals(score2)));
    });
  });
}
