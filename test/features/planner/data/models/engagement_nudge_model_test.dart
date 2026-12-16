import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';

void main() {
  group('EngagementNudgeModel', () {
    final now = DateTime(2026, 5, 16);
    const id = 'nudge-1';
    const studentId = 'student-1';
    const nudgeType = 'overwork';
    const message = 'You have studied 5 hours today, take a break!';
    const severity = 'high';
    const topicId = 'topic-1';

    group('constructor', () {
      test('creates instance with required fields', () {
        final nudge = EngagementNudgeModel(
          id: id,
          studentId: studentId,
          nudgeType: nudgeType,
          message: message,
        );

        expect(nudge.id, id);
        expect(nudge.studentId, studentId);
        expect(nudge.nudgeType, nudgeType);
        expect(nudge.message, message);
        expect(nudge.severity, 'medium');
        expect(nudge.topicId, isNull);
        expect(nudge.wasActedUpon, isFalse);
        expect(nudge.actedUponAt, isNull);
        expect(nudge.sentAt, isA<DateTime>());
      });

      test('accepts all optional fields', () {
        final nudge = EngagementNudgeModel(
          id: id,
          studentId: studentId,
          nudgeType: nudgeType,
          message: message,
          severity: severity,
          topicId: topicId,
          sentAt: now,
          wasActedUpon: true,
          actedUponAt: now,
          hoursStudied: 4.5,
          dayCount: 5,
        );

        expect(nudge.severity, severity);
        expect(nudge.topicId, topicId);
        expect(nudge.sentAt, now);
        expect(nudge.wasActedUpon, isTrue);
        expect(nudge.actedUponAt, now);
        expect(nudge.hoursStudied, 4.5);
        expect(nudge.dayCount, 5);
      });

      test('hoursStudied defaults to null', () {
        final nudge = EngagementNudgeModel(
          id: id,
          studentId: studentId,
          nudgeType: nudgeType,
          message: message,
        );

        expect(nudge.hoursStudied, isNull);
      });

      test('delivery state defaults to pending with no attempts', () {
        final nudge = EngagementNudgeModel(
          id: id,
          studentId: studentId,
          nudgeType: nudgeType,
          message: message,
        );

        expect(nudge.deliveryState, NudgeDeliveryState.pending.name);
        expect(nudge.deliveryAttempts, 0);
        expect(nudge.deliveredAt, isNull);
        expect(nudge.deliveryClaimedAt, isNull);
        expect(nudge.dueCount, isNull);
      });
    });

    group('copyWith', () {
      test('returns identical copy with no args', () {
        final nudge = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
        );
        final copy = nudge.copyWith();
        expect(copy.id, nudge.id);
        expect(copy.message, nudge.message);
        expect(copy.severity, nudge.severity);
      });

      test('updates specified fields', () {
        final nudge = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
        );
        final copy = nudge.copyWith(severity: severity, wasActedUpon: true);
        expect(copy.severity, severity);
        expect(copy.wasActedUpon, isTrue);
        expect(copy.message, message);
      });

      test('updates hoursStudied', () {
        final nudge = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
          hoursStudied: 4.5,
        );
        final copy = nudge.copyWith(hoursStudied: 6.0);
        expect(copy.hoursStudied, 6.0);
        expect(nudge.hoursStudied, 4.5);
      });

      test('clears the delivery claim when asked', () {
        final nudge = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
          deliveryClaimedAt: now,
        );
        expect(nudge.copyWith().deliveryClaimedAt, now);
        expect(
          nudge.copyWith(clearDeliveryClaim: true).deliveryClaimedAt,
          isNull,
        );
      });

      test('updates delivery state and due count', () {
        final nudge = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
        );
        final copy = nudge.copyWith(
          deliveryState: NudgeDeliveryState.delivered.name,
          deliveryAttempts: 2,
          deliveredAt: now,
          dueCount: 7,
        );
        expect(copy.deliveryState, NudgeDeliveryState.delivered.name);
        expect(copy.deliveryAttempts, 2);
        expect(copy.deliveredAt, now);
        expect(copy.dueCount, 7);
        expect(nudge.deliveryState, NudgeDeliveryState.pending.name);
      });

      test('updates dayCount', () {
        final nudge = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
          dayCount: 5,
        );
        final copy = nudge.copyWith(dayCount: 9);
        expect(copy.dayCount, 9);
        expect(nudge.dayCount, 5);
      });
    });

    group('NudgeType enum', () {
      test('has correct values in order', () {
        expect(NudgeType.values, [
          NudgeType.overwork,
          NudgeType.revision,
          NudgeType.planAdjustment,
          NudgeType.lessonReminder,
        ]);
      });
    });

    group('NudgeSeverity enum', () {
      test('has correct values in order', () {
        expect(NudgeSeverity.values, [
          NudgeSeverity.low,
          NudgeSeverity.medium,
          NudgeSeverity.high,
        ]);
      });
    });

    group('sentAt default', () {
      test('defaults to DateTime.now on creation', () {
        final before = DateTime.now().subtract(const Duration(seconds: 1));
        final nudge = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
        );
        final after = DateTime.now().add(const Duration(seconds: 1));
        expect(nudge.sentAt.isAfter(before), isTrue);
        expect(nudge.sentAt.isBefore(after), isTrue);
      });
    });

    group('equality', () {
      test('identical instances are equal', () {
        final a = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
        );
        expect(a == a, isTrue);
      });

      test('different instances are not equal', () {
        final a = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
        );
        final b = EngagementNudgeModel(
          id: 'other', studentId: studentId, nudgeType: nudgeType, message: message,
        );
        expect(a == b, isFalse);
      });

      test('hashCode is consistent', () {
        final a = EngagementNudgeModel(
          id: id, studentId: studentId, nudgeType: nudgeType, message: message,
        );
        expect(a.hashCode, a.hashCode);
      });
    });

    group('serialization', () {
      test('toJson/fromJson round-trip preserves all fields', () {
        final now = DateTime(2026, 5, 19);
        final original = EngagementNudgeModel(
          id: 'rt-1',
          studentId: 'student-1',
          nudgeType: 'overwork',
          message: 'Take a break!',
          severity: 'high',
          topicId: 'topic-1',
          sentAt: now,
          wasActedUpon: true,
          actedUponAt: now,
          hoursStudied: 4.5,
          dayCount: 5,
        );
        final json = original.toJson();
        final restored = EngagementNudgeModel.fromJson(json);
        expect(restored.id, original.id);
        expect(restored.studentId, original.studentId);
        expect(restored.nudgeType, original.nudgeType);
        expect(restored.message, original.message);
        expect(restored.severity, original.severity);
        expect(restored.topicId, original.topicId);
        expect(restored.sentAt, original.sentAt);
        expect(restored.wasActedUpon, original.wasActedUpon);
        expect(restored.actedUponAt, original.actedUponAt);
        expect(restored.hoursStudied, original.hoursStudied);
        expect(restored.dayCount, original.dayCount);
      });

      test('dayCount defaults to null in JSON round-trip', () {
        final original = EngagementNudgeModel(
          id: 'rt-3',
          studentId: 'student-1',
          nudgeType: 'revision',
          message: 'Review soon.',
        );
        final restored = EngagementNudgeModel.fromJson(original.toJson());
        expect(restored.dayCount, isNull);
      });

      test('toJson/fromJson round-trip with null optionals', () {
        final original = EngagementNudgeModel(
          id: 'rt-2',
          studentId: 'student-1',
          nudgeType: 'motivation',
          message: 'Keep going!',
        );
        final json = original.toJson();
        final restored = EngagementNudgeModel.fromJson(json);
        expect(restored.severity, 'medium');
        expect(restored.topicId, isNull);
        expect(restored.wasActedUpon, isFalse);
        expect(restored.actedUponAt, isNull);
      });
    });
  });
}
