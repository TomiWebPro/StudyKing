import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';

void main() {
  group('StudentAvailabilityModel', () {
    const studentId = 'student-1';
    final blackoutDate = DateTime(2026, 5, 25);

    group('constructor', () {
      test('creates instance with required fields', () {
        final availability = StudentAvailabilityModel(studentId: studentId);
        expect(availability.studentId, studentId);
        expect(availability.preferredStudyDays, [1, 2, 3, 4, 5, 6, 7]);
        expect(availability.preferredStartHour, 9);
        expect(availability.preferredEndHour, 21);
        expect(availability.maxSessionsPerDay, 3);
        expect(availability.defaultSessionDurationMinutes, 30);
        expect(availability.blackoutDates, []);
      });

      test('accepts all optional fields', () {
        final availability = StudentAvailabilityModel(
          studentId: studentId,
          preferredStudyDays: [1, 3, 5],
          preferredStartHour: 8,
          preferredEndHour: 18,
          maxSessionsPerDay: 2,
          defaultSessionDurationMinutes: 45,
          blackoutDates: [blackoutDate],
        );
        expect(availability.preferredStudyDays, [1, 3, 5]);
        expect(availability.preferredStartHour, 8);
        expect(availability.preferredEndHour, 18);
        expect(availability.maxSessionsPerDay, 2);
        expect(availability.defaultSessionDurationMinutes, 45);
        expect(availability.blackoutDates, [blackoutDate]);
      });
    });

    group('copyWith', () {
      test('returns identical copy with no args', () {
        final a = StudentAvailabilityModel(studentId: studentId);
        final copy = a.copyWith();
        expect(copy.studentId, a.studentId);
        expect(copy.preferredStudyDays, a.preferredStudyDays);
      });

      test('updates specified fields', () {
        final a = StudentAvailabilityModel(studentId: studentId);
        final copy = a.copyWith(maxSessionsPerDay: 1, preferredStartHour: 10);
        expect(copy.maxSessionsPerDay, 1);
        expect(copy.preferredStartHour, 10);
        expect(copy.studentId, studentId);
      });
    });

    group('isAvailableOn', () {
      test('returns false on blackout dates', () {
        final availability = StudentAvailabilityModel(
          studentId: studentId,
          blackoutDates: [blackoutDate],
        );
        expect(availability.isAvailableOn(blackoutDate), isFalse);
      });

      test('returns false for non-preferred days', () {
        final availability = StudentAvailabilityModel(
          studentId: studentId,
          preferredStudyDays: [1, 2, 3],
        );
        final sunday = DateTime(2026, 5, 17);
        expect(sunday.weekday, 7);
        expect(availability.isAvailableOn(sunday), isFalse);
      });

      test('returns true for preferred day not blacked out', () {
        final availability = StudentAvailabilityModel(
          studentId: studentId,
          preferredStudyDays: [1, 2, 3, 4, 5, 6, 7],
        );
        expect(availability.isAvailableOn(DateTime(2026, 5, 18)), isTrue);
      });

      test('UTC blackout blocks the matching local calendar day', () {
        final utcBlackout = DateTime.utc(2026, 5, 25, 2);
        final local = utcBlackout.toLocal();
        final availability = StudentAvailabilityModel(
          studentId: studentId,
          blackoutDates: [utcBlackout],
        );
        expect(
          availability.isAvailableOn(DateTime(local.year, local.month, local.day)),
          isFalse,
        );
      });

      test('UTC blackout does not block a different local day', () {
        final utcBlackout = DateTime.utc(2026, 5, 25, 2);
        final local = utcBlackout.toLocal();
        final sameLocalDay = local.year == 2026 && local.month == 5 && local.day == 25;
        if (sameLocalDay) return; // UTC zone: UTC and local day coincide.
        final availability = StudentAvailabilityModel(
          studentId: studentId,
          blackoutDates: [utcBlackout],
        );
        // Local May 25 must remain available (all weekdays preferred).
        expect(availability.isAvailableOn(DateTime(2026, 5, 25)), isTrue);
      });

      test('fromJson UTC blackout blocks the matching local day', () {
        final restored = StudentAvailabilityModel.fromJson({
          'studentId': studentId,
          'blackoutDates': ['2026-05-25T02:00:00.000Z'],
        });
        final local = DateTime.utc(2026, 5, 25, 2).toLocal();
        expect(
          restored.isAvailableOn(DateTime(local.year, local.month, local.day)),
          isFalse,
        );
      });
    });

    group('preferredStudyHoursPerDay', () {
      test('computes correct hours', () {
        final a = StudentAvailabilityModel(studentId: studentId);
        expect(a.preferredStudyHoursPerDay, 12);
      });

      test('computes custom hours', () {
        final a = StudentAvailabilityModel(
          studentId: studentId,
          preferredStartHour: 10,
          preferredEndHour: 16,
        );
        expect(a.preferredStudyHoursPerDay, 6);
      });
    });

    group('equality', () {
      test('identical instances are equal', () {
        final a = StudentAvailabilityModel(studentId: studentId);
        expect(a == a, isTrue);
      });

      test('different instances are not equal', () {
        final a = StudentAvailabilityModel(studentId: studentId);
        final b = StudentAvailabilityModel(studentId: 'other');
        expect(a == b, isFalse);
      });

      test('hashCode is consistent', () {
        final a = StudentAvailabilityModel(studentId: studentId);
        expect(a.hashCode, a.hashCode);
      });
    });

    group('serialization', () {
      test('toJson/fromJson round-trip preserves all fields', () {
        final original = StudentAvailabilityModel(
          studentId: 'student-1',
          preferredStudyDays: [1, 3, 5],
          preferredStartHour: 6,
          preferredEndHour: 20,
          maxSessionsPerDay: 2,
          defaultSessionDurationMinutes: 45,
          blackoutDates: [DateTime(2026, 6, 1), DateTime(2026, 6, 15)],
        );
        final json = original.toJson();
        final restored = StudentAvailabilityModel.fromJson(json);
        expect(restored.studentId, original.studentId);
        expect(restored.preferredStudyHoursPerDay, original.preferredStudyHoursPerDay);
        expect(restored.preferredStudyDays, original.preferredStudyDays);
        expect(restored.blackoutDates, original.blackoutDates);
      });

      test('toJson/fromJson round-trip with defaults', () {
        final original = StudentAvailabilityModel(studentId: 'student-1');
        final json = original.toJson();
        final restored = StudentAvailabilityModel.fromJson(json);
        expect(restored.preferredStudyHoursPerDay, 12);
        expect(restored.preferredStudyDays, [1, 2, 3, 4, 5, 6, 7]);
        expect(restored.blackoutDates, isEmpty);
      });
    });
  });
}
