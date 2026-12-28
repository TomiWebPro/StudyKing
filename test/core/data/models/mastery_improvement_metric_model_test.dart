import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';

void main() {
  group('MasteryImprovementMetric', () {
    final baseDate = DateTime(2025, 1, 15);

    test('creates metric with all fields', () {
      final metric = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.8,
        accuracyDelta: 0.3,
        previousMasteryLevel: 0.4,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.browsing,
        currentLevel: MasteryLevel.developing,
      );

      expect(metric.date, baseDate);
      expect(metric.studentId, 'stu1');
      expect(metric.topicId, 'topic1');
      expect(metric.previousAccuracy, 0.5);
      expect(metric.currentAccuracy, 0.8);
      expect(metric.accuracyDelta, 0.3);
    });

    test('leveledUp returns true when level increased', () {
      final metric = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.8,
        accuracyDelta: 0.3,
        previousMasteryLevel: 0.4,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.novice,
        currentLevel: MasteryLevel.proficient,
      );

      expect(metric.leveledUp, isTrue);
    });

    test('leveledUp returns false when level decreased', () {
      final metric = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.8,
        currentAccuracy: 0.5,
        accuracyDelta: -0.3,
        previousMasteryLevel: 0.7,
        currentMasteryLevel: 0.4,
        previousLevel: MasteryLevel.proficient,
        currentLevel: MasteryLevel.novice,
      );

      expect(metric.leveledUp, isFalse);
    });

    test('leveledUp returns false when same level', () {
      final metric = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.6,
        currentAccuracy: 0.7,
        accuracyDelta: 0.1,
        previousMasteryLevel: 0.5,
        currentMasteryLevel: 0.6,
        previousLevel: MasteryLevel.developing,
        currentLevel: MasteryLevel.developing,
      );

      expect(metric.leveledUp, isFalse);
    });

    test('toJson produces correct map', () {
      final metric = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.8,
        accuracyDelta: 0.3,
        previousMasteryLevel: 0.4,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.browsing,
        currentLevel: MasteryLevel.developing,
        metadata: {'source': 'mock'},
      );

      final json = metric.toJson();

      expect(json['date'], baseDate.toUtc().toIso8601String());
      expect(json['studentId'], 'stu1');
      expect(json['topicId'], 'topic1');
      expect(json['previousAccuracy'], 0.5);
      expect(json['currentAccuracy'], 0.8);
      expect(json['accuracyDelta'], 0.3);
      expect(json['previousMasteryLevel'], 0.4);
      expect(json['currentMasteryLevel'], 0.7);
      expect(json['previousLevel'], MasteryLevel.browsing.index);
      expect(json['currentLevel'], MasteryLevel.developing.index);
      expect(json['leveledUp'], isTrue);
      expect(json['metadata'], {'source': 'mock'});
    });

    test('toJson omits metadata when null', () {
      final metric = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.5,
        accuracyDelta: 0.0,
        previousMasteryLevel: 0.4,
        currentMasteryLevel: 0.4,
        previousLevel: MasteryLevel.novice,
        currentLevel: MasteryLevel.novice,
      );

      final json = metric.toJson();
      expect(json['metadata'], isNull);
      expect(json['leveledUp'], isFalse);
    });

    test('fromJson round-trips a toJson map', () {
      final original = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.8,
        accuracyDelta: 0.3,
        previousMasteryLevel: 0.4,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.browsing,
        currentLevel: MasteryLevel.developing,
        metadata: {'source': 'mock'},
      );

      final restored = MasteryImprovementMetric.fromJson(original.toJson());

      // toJson serializes UTC, so compare instants, not zones.
      expect(restored.date.millisecondsSinceEpoch,
          original.date.millisecondsSinceEpoch);
      expect(restored.studentId, 'stu1');
      expect(restored.topicId, 'topic1');
      expect(restored.previousAccuracy, 0.5);
      expect(restored.currentAccuracy, 0.8);
      expect(restored.accuracyDelta, 0.3);
      expect(restored.previousMasteryLevel, 0.4);
      expect(restored.currentMasteryLevel, 0.7);
      expect(restored.previousLevel, MasteryLevel.browsing);
      expect(restored.currentLevel, MasteryLevel.developing);
      expect(restored.metadata, {'source': 'mock'});
      expect(restored.leveledUp, isTrue);
    });

    test('fromJson ignores computed and envelope keys', () {
      final restored = MasteryImprovementMetric.fromJson({
        'date': baseDate.toIso8601String(),
        'studentId': 'stu1',
        'topicId': 'topic1',
        'previousAccuracy': 0.5,
        'currentAccuracy': 0.8,
        'accuracyDelta': 0.3,
        'previousMasteryLevel': 0.4,
        'currentMasteryLevel': 0.7,
        'previousLevel': MasteryLevel.novice.index,
        'currentLevel': MasteryLevel.developing.index,
        'leveledUp': true,
        '_backupRecordType': 'MasteryImprovementMetric',
      });

      expect(restored.previousLevel, MasteryLevel.novice);
      expect(restored.currentLevel, MasteryLevel.developing);
      expect(restored.metadata, isNull);
    });

    test('fromJson falls back to defaults for missing or malformed values',
        () {
      final restored = MasteryImprovementMetric.fromJson({
        'previousLevel': 99,
        'currentLevel': -3,
      });

      expect(restored.studentId, isEmpty);
      expect(restored.previousAccuracy, 0.0);
      // Documented fallback for corrupt enum indexes: the neutral first level,
      // never a clamp to the last value (which would grant a corrupt record
      // "expert") - see #565.
      expect(restored.previousLevel, MasteryLevel.novice);
      expect(restored.currentLevel, MasteryLevel.novice);
    });

    test('fromJson round-trips toJson (backup restore regression)', () {
      final metric = MasteryImprovementMetric(
        date: baseDate,
        studentId: 'stu1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.8,
        accuracyDelta: 0.3,
        previousMasteryLevel: 0.4,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.browsing,
        currentLevel: MasteryLevel.proficient,
        metadata: {'source': 'backup'},
      );

      final restored = MasteryImprovementMetric.fromJson(metric.toJson());

      // toJson serializes UTC, so compare instants, not zones.
      expect(restored.date.millisecondsSinceEpoch,
          metric.date.millisecondsSinceEpoch);
      expect(restored.studentId, metric.studentId);
      expect(restored.topicId, metric.topicId);
      expect(restored.previousAccuracy, metric.previousAccuracy);
      expect(restored.currentAccuracy, metric.currentAccuracy);
      expect(restored.accuracyDelta, metric.accuracyDelta);
      expect(restored.previousMasteryLevel, metric.previousMasteryLevel);
      expect(restored.currentMasteryLevel, metric.currentMasteryLevel);
      expect(restored.previousLevel, metric.previousLevel);
      expect(restored.currentLevel, metric.currentLevel);
      expect(restored.leveledUp, isTrue);
      expect(restored.metadata, {'source': 'backup'});
    });

    test('fromJson accepts int numbers and null metadata', () {
      final restored = MasteryImprovementMetric.fromJson({
        'date': baseDate.toIso8601String(),
        'studentId': 'stu1',
        'topicId': 'topic1',
        'previousAccuracy': 0,
        'currentAccuracy': 1,
        'accuracyDelta': 1,
        'previousMasteryLevel': 0,
        'currentMasteryLevel': 1,
        'previousLevel': 0,
        'currentLevel': 1,
        'metadata': null,
      });

      expect(restored.previousAccuracy, 0.0);
      expect(restored.currentAccuracy, 1.0);
      expect(restored.previousLevel, MasteryLevel.novice);
      expect(restored.currentLevel, MasteryLevel.browsing);
      expect(restored.metadata, isNull);
    });

    test('fromJson bounds-checks out-of-range level indices', () {
      final restored = MasteryImprovementMetric.fromJson({
        'date': baseDate.toIso8601String(),
        'studentId': 'stu1',
        'topicId': 'topic1',
        'previousAccuracy': 0.5,
        'currentAccuracy': 0.8,
        'accuracyDelta': 0.3,
        'previousMasteryLevel': 0.4,
        'currentMasteryLevel': 0.7,
        'previousLevel': -5,
        'currentLevel': 999,
      });

      // Out-of-range indexes decode to the documented neutral fallback
      // instead of clamping - a corrupt record must not claim "expert" (#565).
      expect(restored.previousLevel, MasteryLevel.novice);
      expect(restored.currentLevel, MasteryLevel.novice);
    });

    test('fromJson accepts a DateTime instance and malformed date', () {
      final withDateTime = MasteryImprovementMetric.fromJson({
        'date': baseDate,
        'studentId': 'stu1',
        'topicId': 'topic1',
      });
      expect(withDateTime.date, baseDate);

      final malformed = MasteryImprovementMetric.fromJson({
        'date': 'not-a-date',
        'studentId': 42,
        'topicId': null,
      });
      expect(malformed.date, DateTime.fromMillisecondsSinceEpoch(0));
      expect(malformed.studentId, isEmpty);
      expect(malformed.topicId, isEmpty);
    });
  });
}
