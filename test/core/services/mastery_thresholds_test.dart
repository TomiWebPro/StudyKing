import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/services/mastery_thresholds.dart';

void main() {
  group('MasteryThresholds', () {
    test('defaults to 80% mastery', () {
      expect(MasteryThresholds.defaultThreshold, 0.8);
    });

    test('level scores are monotonic and match the documented gates', () {
      final scores = MasteryLevel.values
          .map(MasteryThresholds.scoreForLevel)
          .toList();
      for (var i = 1; i < scores.length; i++) {
        expect(scores[i], greaterThan(scores[i - 1]));
      }
      expect(MasteryThresholds.scoreForLevel(MasteryLevel.developing), 0.6);
      expect(MasteryThresholds.scoreForLevel(MasteryLevel.proficient), 0.8);
      expect(MasteryThresholds.scoreForLevel(MasteryLevel.expert), 0.9);
    });

    test('isMastered honours a configured threshold', () {
      // A topic at 0.75 is included at 0.7 and excluded at 0.8.
      expect(MasteryThresholds.isMastered(0.75, threshold: 0.7), isTrue);
      expect(MasteryThresholds.isMastered(0.75, threshold: 0.8), isFalse);
      expect(MasteryThresholds.isMastered(0.75), isFalse);
    });

    test('isLevelMastered maps levels onto the threshold', () {
      expect(MasteryThresholds.isLevelMastered(MasteryLevel.proficient), isTrue);
      expect(
        MasteryThresholds.isLevelMastered(MasteryLevel.developing),
        isFalse,
      );
      expect(
        MasteryThresholds.isLevelMastered(
          MasteryLevel.proficient,
          threshold: 0.9,
        ),
        isFalse,
      );
      expect(
        MasteryThresholds.isLevelMastered(MasteryLevel.expert, threshold: 0.9),
        isTrue,
      );
    });

    group('isStateMastered', () {
      MasteryState state({required double accuracy, required int attempts}) =>
          MasteryState.initial(studentId: 's1', topicId: 't1').copyWith(
            accuracy: accuracy,
            totalAttempts: attempts,
          );

      test('one correct answer is not mastery', () {
        expect(
          MasteryThresholds.isStateMastered(state(accuracy: 1.0, attempts: 1)),
          isFalse,
        );
      });

      test('accuracy backed by enough attempts is mastery', () {
        expect(
          MasteryThresholds.isStateMastered(state(accuracy: 0.8, attempts: 5)),
          isTrue,
        );
      });

      test('restored accuracy without attempts is not mastery', () {
        expect(
          MasteryThresholds.isStateMastered(state(accuracy: 0.9, attempts: 0)),
          isFalse,
        );
      });

      test('honours a configured threshold', () {
        final s = state(accuracy: 0.75, attempts: 5);
        expect(MasteryThresholds.isStateMastered(s, threshold: 0.7), isTrue);
        expect(MasteryThresholds.isStateMastered(s, threshold: 0.8), isFalse);
      });

      test('honours a configured attempt floor', () {
        final s = state(accuracy: 0.9, attempts: 2);
        expect(MasteryThresholds.isStateMastered(s), isFalse);
        expect(MasteryThresholds.isStateMastered(s, minAttempts: 2), isTrue);
      });
    });
  });
}
