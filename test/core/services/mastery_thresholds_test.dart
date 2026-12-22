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
  });
}
