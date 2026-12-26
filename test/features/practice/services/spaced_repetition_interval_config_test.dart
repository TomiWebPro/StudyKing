import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

void main() {
  group('SpacedRepetitionEngine caller-supplied interval bounds', () {
    const engine = SpacedRepetitionEngine();
    final now = DateTime(2026, 1, 1, 12, 0);

    QuestionSRData wellKnown() => QuestionSRData(
          repetitions: 5,
          easeFactor: 2.5,
          previousInterval: const Duration(days: 60),
          lastReview: now,
        );

    test('a max interval of 30 days caps a well-known question at 30 days',
        () {
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        currentData: wellKnown(),
        now: now,
        maxInterval: const Duration(days: 30),
      );

      // Uncapped SM-2 would grow 60d x 2.5 = 150d.
      expect(result.updatedData.previousInterval,
          const Duration(days: 30));
      expect(result.nextReview, now.add(const Duration(days: 30)));
    });

    test('without caller bounds the historical 200-day cap still applies',
        () {
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        currentData: QuestionSRData(
          repetitions: 5,
          easeFactor: 2.5,
          previousInterval: const Duration(days: 100),
          lastReview: now,
        ),
        now: now,
      );

      // Uncapped SM-2 would grow 100d x 2.5 = 250d.
      expect(result.updatedData.previousInterval,
          SpacedRepetitionEngine.maxInterval);
    });

    test('a minimum floors the first correct review instead of 1 day', () {
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
        minInterval: const Duration(days: 7),
      );

      expect(result.updatedData.previousInterval,
          const Duration(days: 7));
      expect(result.nextReview, now.add(const Duration(days: 7)));
    });

    test('a minimum floors grown intervals below it', () {
      final first = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
      );
      final second = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        currentData: first.updatedData,
        now: now,
        minInterval: const Duration(days: 7),
      );

      // The second correct review would naturally be 6 days.
      expect(second.updatedData.previousInterval,
          const Duration(days: 7));
    });

    test('a lapse still resets to 1 day even with a high minimum', () {
      final correct = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
        minInterval: const Duration(days: 7),
      );
      final lapse = engine.scheduleReview(
        questionId: 'q1',
        grade: 1,
        currentData: correct.updatedData,
        now: now,
        minInterval: const Duration(days: 7),
      );

      expect(lapse.updatedData.repetitions, 0);
      expect(lapse.updatedData.previousInterval,
          SpacedRepetitionEngine.initialInterval);
    });

    test('an inverted max below the min resolves to the min', () {
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
        minInterval: const Duration(days: 30),
        maxInterval: const Duration(days: 7),
      );

      expect(result.updatedData.previousInterval,
          const Duration(days: 30));
    });

    test('migrateFromLegacy clamps a far-future seed to the caller max',
        () {
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: now.add(const Duration(days: 400)),
        legacyLastReview: now,
        totalAttempts: 10,
        accuracy: 0.95,
        now: now,
        maxInterval: const Duration(days: 30),
      );

      expect(result.nextReview, now.add(const Duration(days: 30)));
    });
  });
}
