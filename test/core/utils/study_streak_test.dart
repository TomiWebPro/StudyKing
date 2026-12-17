import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/study_streak.dart';

void main() {
  group('meanScoreByDay', () {
    test('collapses several sessions of one day to their mean', () {
      final scores = meanScoreByDay([
        (date: DateTime(2024, 6, 2, 8), score: 0.9),
        (date: DateTime(2024, 6, 2, 20), score: 0.1),
        (date: DateTime(2024, 6, 1, 12), score: 0.4),
      ]);

      expect(scores[DateTime(2024, 6, 2)], closeTo(0.5, 0.0001));
      expect(scores[DateTime(2024, 6, 1)], closeTo(0.4, 0.0001));
    });

    test('normalizes entry times to calendar midnights', () {
      final scores = meanScoreByDay([
        (date: DateTime(2024, 6, 2, 23, 59), score: 0.2),
      ]);

      expect(scores.keys.single, DateTime(2024, 6, 2));
    });

    test('returns an empty map for no entries', () {
      expect(meanScoreByDay(const []), isEmpty);
    });
  });

  group('lowAdherenceStreakDays', () {
    final now = DateTime(2024, 6, 3, 12);
    DateTime day(int offset) => DateTime(2024, 6, 3 + offset);

    test('partial today does not extend the streak', () {
      // Today is still accumulating sessions: a low score now is not a
      // finished low day.
      final days = lowAdherenceStreakDays({
        day(0): 0.1,
        day(-1): 0.2,
        day(-2): 0.3,
      }, now);

      expect(days, [day(-1), day(-2)]);
    });

    test('finished today at the threshold ends the run', () {
      // A today already at/above the threshold is evaluated as a good
      // day, so the low run is over even though yesterday was low.
      final days = lowAdherenceStreakDays({
        day(0): 0.5,
        day(-1): 0.2,
      }, now);

      expect(days, isEmpty);
    });

    test('absent today keeps yesterday\'s run', () {
      final days = lowAdherenceStreakDays({
        day(-1): 0.2,
        day(-2): 0.4,
      }, now);

      expect(days, [day(-1), day(-2)]);
    });

    test('a gap or a good day breaks the chain', () {
      expect(
        lowAdherenceStreakDays({day(-1): 0.2, day(-3): 0.2}, now),
        [day(-1)],
      );
      expect(
        lowAdherenceStreakDays({day(-1): 0.2, day(-2): 0.8}, now),
        [day(-1)],
      );
    });

    test('a stale run with no record yesterday is not current', () {
      expect(
        lowAdherenceStreakDays({day(-3): 0.2, day(-4): 0.2}, now),
        isEmpty,
      );
    });

    test('honours a custom threshold', () {
      expect(
        lowAdherenceStreakDays({day(-1): 0.6}, now, threshold: 0.7),
        [day(-1)],
      );
      expect(
        lowAdherenceStreakDays({day(-1): 0.6}, now, threshold: 0.5),
        isEmpty,
      );
    });
  });
}
