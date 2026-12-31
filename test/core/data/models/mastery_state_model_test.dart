import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';

void main() {
  test('pooledAccuracy weighs a topic by its attempts (#1739)', () {
    MasteryState state(String topic, int correct, int total) => MasteryState(
          studentId: 's1',
          topicId: topic,
          correctAttempts: correct,
          totalAttempts: total,
          accuracy: total == 0 ? 1.0 : correct / total,
          lastAttempt: DateTime(2026),
          lastUpdated: DateTime(2026),
        );

    expect(
      MasteryState.pooledAccuracy([state('a', 90, 100), state('b', 0, 1)]),
      closeTo(90 / 101, 1e-9),
    );
    // Nothing attempted says nothing, whatever a restored row claims.
    expect(MasteryState.pooledAccuracy([state('c', 0, 0)]), 0.0);
    expect(MasteryState.pooledAccuracy(const []), 0.0);
  });

  group('MasteryState', () {
    final baseTime = DateTime(2025, 1, 15, 10, 0, 0);

    test('initial factory creates state with defaults', () {
      final state = MasteryState.initial(
        studentId: 'stu1',
        topicId: 'topic1',
      );
      expect(state.studentId, 'stu1');
      expect(state.topicId, 'topic1');
      expect(state.accuracy, 0.0);
      expect(state.masteryLevel, MasteryLevel.novice);
      expect(state.totalAttempts, 0);
      expect(state.correctAttempts, 0);
      expect(state.subjectId, isEmpty);
    });

    test('initial factory accepts subjectId', () {
      final state = MasteryState.initial(
        studentId: 'stu1',
        topicId: 'topic1',
        subjectId: 'chemistry-101',
      );
      expect(state.subjectId, 'chemistry-101');
    });

    test('initial factory uses an epoch lastAttempt sentinel (#2450)', () {
      // A never-attempted state must not look like fresh activity to
      // streak/recency walks, so lastAttempt is the epoch, not now.
      final before = DateTime.now();
      final state = MasteryState.initial(studentId: 'stu1', topicId: 'topic1');
      expect(state.totalAttempts, 0);
      expect(state.lastAttempt.year, 1970);
      expect(state.lastAttempt.isBefore(before), isTrue);
    });

    test('toJson and fromJson round-trip', () {
      final state = MasteryState(
        studentId: 'stu1',
        topicId: 'topic1',
        accuracy: 0.85,
        confidenceTrend: 0.7,
        speedTrend: 0.6,
        forgettingRisk: 0.1,
        totalAttempts: 20,
        correctAttempts: 17,
        averageTimeMs: 30000,
        lastAttempt: baseTime,
        lastUpdated: baseTime,
        currentStreak: 5,
        bestStreak: 8,
        recentConfidence: [3, 4, 5],
        recentAccuracy: [0.8, 0.9, 1.0],
        masteryLevel: MasteryLevel.proficient,
        readinessScore: 0.75,
        reviewUrgency: 0.3,
        weakSubtopics: ['algebra'],
      );

      final json = state.toJson();
      final restored = MasteryState.fromJson(json);

      expect(restored.studentId, state.studentId);
      expect(restored.topicId, state.topicId);
      expect(restored.accuracy, state.accuracy);
      expect(restored.confidenceTrend, state.confidenceTrend);
      expect(restored.speedTrend, state.speedTrend);
      expect(restored.forgettingRisk, state.forgettingRisk);
      expect(restored.totalAttempts, state.totalAttempts);
      expect(restored.correctAttempts, state.correctAttempts);
      expect(restored.averageTimeMs, state.averageTimeMs);
      // toJson serializes UTC, so compare instants, not zones.
      expect(restored.lastAttempt.millisecondsSinceEpoch,
          state.lastAttempt.millisecondsSinceEpoch);
      expect(restored.lastUpdated.millisecondsSinceEpoch,
          state.lastUpdated.millisecondsSinceEpoch);
      expect(restored.currentStreak, state.currentStreak);
      expect(restored.bestStreak, state.bestStreak);
      expect(restored.recentConfidence, state.recentConfidence);
      expect(restored.recentAccuracy, state.recentAccuracy);
      expect(restored.masteryLevel, state.masteryLevel);
      expect(restored.readinessScore, state.readinessScore);
      expect(restored.reviewUrgency, state.reviewUrgency);
      expect(restored.weakSubtopics, state.weakSubtopics);
      expect(restored.subjectId, state.subjectId);
    });

    test('fromJson restores dates as local time (#3350)', () {
      // 00:30 local: in a UTC+2 zone this is the previous UTC day, the
      // skew that made restored mastery rows bucket on the UTC day.
      final local = DateTime(2026, 1, 15, 0, 30);
      final state = MasteryState(
        studentId: 'stu1',
        topicId: 'topic1',
        lastAttempt: local,
        lastUpdated: local,
      );

      final restored = MasteryState.fromJson(state.toJson());

      expect(restored.lastAttempt.isUtc, isFalse);
      expect(restored.lastUpdated.isUtc, isFalse);
      expect(restored.lastAttempt, local);
      expect(restored.lastUpdated, local);
      expect(
        [restored.lastAttempt.year, restored.lastAttempt.month,
            restored.lastAttempt.day, restored.lastAttempt.hour],
        [2026, 1, 15, 0],
      );
    });

    test('toJson and fromJson round-trip with defaults', () {
      final state = MasteryState.initial(
        studentId: 'stu1',
        topicId: 'topic1',
      );
      final json = state.toJson();
      final restored = MasteryState.fromJson(json);

      expect(restored.studentId, 'stu1');
      expect(restored.topicId, 'topic1');
      expect(restored.accuracy, 0.0);
      expect(restored.masteryLevel, MasteryLevel.novice);
    });

    group('fromJson masteryLevel hardening', () {
      Map<String, dynamic> baseJson() => MasteryState.initial(
        studentId: 'stu1',
        topicId: 'topic1',
      ).toJson();

      test('out-of-range masteryLevel restores as novice', () {
        for (final raw in [7, 999, -1]) {
          final json = baseJson()..['masteryLevel'] = raw;
          expect(
            MasteryState.fromJson(json).masteryLevel,
            MasteryLevel.novice,
            reason: 'raw=$raw',
          );
        }
      });

      test('a level name decodes like the Hive adapter does (#2619)', () {
        for (final level in MasteryLevel.values) {
          final json = baseJson()..['masteryLevel'] = level.name;
          expect(MasteryState.fromJson(json).masteryLevel, level);
        }
      });

      test('non-int masteryLevel restores as novice', () {
        for (final raw in <Object?>['unknown', 2.5, true, null]) {
          final json = baseJson()..['masteryLevel'] = raw;
          expect(
            MasteryState.fromJson(json).masteryLevel,
            MasteryLevel.novice,
            reason: 'raw=$raw',
          );
        }
        final missing = baseJson()..remove('masteryLevel');
        expect(
          MasteryState.fromJson(missing).masteryLevel,
          MasteryLevel.novice,
        );
      });

      test('valid masteryLevel index restores exact level', () {
        for (final level in MasteryLevel.values) {
          final json = baseJson()..['masteryLevel'] = level.index;
          expect(MasteryState.fromJson(json).masteryLevel, level);
        }
      });
    });

    test('copyWith updates specified fields', () {
      final state = MasteryState.initial(
        studentId: 'stu1',
        topicId: 'topic1',
      );

      final updated = state.copyWith(
        accuracy: 0.9,
        masteryLevel: MasteryLevel.expert,
      );

      expect(updated.accuracy, 0.9);
      expect(updated.masteryLevel, MasteryLevel.expert);
      expect(updated.studentId, 'stu1');
    });

    test('copyWith retains unspecified fields', () {
      final state = MasteryState.initial(
        studentId: 'stu1',
        topicId: 'topic1',
      );

      final updated = state.copyWith(accuracy: 0.5);
      expect(updated.studentId, 'stu1');
      expect(updated.topicId, 'topic1');
      expect(updated.masteryLevel, MasteryLevel.novice);
    });

    test('MasteryLevel enum has correct ordering', () {
      expect(MasteryLevel.novice.index, 0);
      expect(MasteryLevel.browsing.index, 1);
      expect(MasteryLevel.developing.index, 2);
      expect(MasteryLevel.proficient.index, 3);
      expect(MasteryLevel.expert.index, 4);
    });

    group('reviewUrgencyAt (#1351)', () {
      MasteryState stateAt(DateTime lastAttempt, {double reviewUrgency = 0.0}) =>
          MasteryState(
            studentId: 'stu1',
            topicId: 'topic1',
            lastAttempt: lastAttempt,
            lastUpdated: lastAttempt,
            reviewUrgency: reviewUrgency,
            forgettingRisk: 0.2,
          );

      test('grows with the time since the last attempt', () {
        final state = stateAt(baseTime);

        final sameDay = state.reviewUrgencyAt(baseTime.add(const Duration(hours: 2)));
        final oneDay = state.reviewUrgencyAt(baseTime.add(const Duration(days: 1)));
        final fiveDays = state.reviewUrgencyAt(baseTime.add(const Duration(days: 5)));
        final thirtyDays = state.reviewUrgencyAt(baseTime.add(const Duration(days: 30)));

        expect(sameDay, lessThan(oneDay));
        expect(oneDay, lessThan(fiveDays));
        expect(fiveDays, lessThan(thirtyDays));
      });

      test('ignores the urgency persisted at write time', () {
        // The neglected topic was stored with a low urgency right after its
        // last review; the fresh one carries a high urgency from before its
        // review. Read-time urgency must invert that stale ranking.
        final neglected = stateAt(
          baseTime.subtract(const Duration(days: 20)),
          reviewUrgency: 0.1,
        );
        final fresh = stateAt(baseTime, reviewUrgency: 0.9);

        expect(
          neglected.reviewUrgencyAt(baseTime),
          greaterThan(fresh.reviewUrgencyAt(baseTime)),
        );
      });

      test('shares its bands with the write-time calculation', () {
        // Same inputs as MasteryCalculationService.recordAttempt: the band
        // values are the single source both paths use.
        expect(MasteryState.reviewUrgencyFor(0, 0.2), closeTo(0.1, 1e-9));
        expect(MasteryState.reviewUrgencyFor(1, 0.2), closeTo(0.3, 1e-9));
        expect(MasteryState.reviewUrgencyFor(3, 0.2), closeTo(0.54, 1e-9));
        expect(MasteryState.reviewUrgencyFor(5, 0.2), closeTo(0.73, 1e-9));
        expect(MasteryState.reviewUrgencyFor(30, 0.2), closeTo(0.92, 1e-9));
        expect(MasteryState.reviewUrgencyFor(30, 5.0), 1.0, reason: 'clamped');
      });
    });

    test('fromJson falls back to novice for a corrupt masteryLevel (#565)', () {
      Map<String, dynamic> json(Object? level) => {
            'studentId': 's1',
            'topicId': 't1',
            'lastAttempt': baseTime.toIso8601String(),
            'lastUpdated': baseTime.toIso8601String(),
            'masteryLevel': level,
          };

      for (final corrupt in [999, -1, 'x', null]) {
        expect(
          MasteryState.fromJson(json(corrupt)).masteryLevel,
          MasteryLevel.novice,
          reason: 'masteryLevel=$corrupt',
        );
      }
    });
  });
}
