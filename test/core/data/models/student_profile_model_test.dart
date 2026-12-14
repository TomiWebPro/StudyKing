import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';

void main() {
  group('StudentProfileModel', () {
    test('empty factory has no signals and isEmpty is true', () {
      final profile = StudentProfileModel.empty('stu-1');
      expect(profile.studentId, 'stu-1');
      expect(profile.goals, isEmpty);
      expect(profile.preferredMethods, isEmpty);
      expect(profile.workloadLimitMinutesPerDay, isNull);
      expect(profile.maxSessionMinutes, isNull);
      expect(profile.commitments, isEmpty);
      expect(profile.fatigueLevel, isNull);
      expect(profile.isEmpty, isTrue);
      expect(profile.toPromptBlock(), isNull);
    });

    test('toPromptBlock includes all signals in invariant English', () {
      final profile = StudentProfileModel(
        studentId: 'stu-1',
        goals: ['learn organic chemistry in 180 days'],
        preferredMethods: ['visual', 'practice'],
        workloadLimitMinutesPerDay: 120,
        maxSessionMinutes: 45,
        commitments: ['football Tue 18:00'],
        fatigueLevel: 'high',
      );
      final block = profile.toPromptBlock();
      expect(block, isNotNull);
      expect(block, contains('Student profile'));
      expect(block, contains('learn organic chemistry in 180 days'));
      expect(block, contains('visual'));
      expect(block, contains('120 min/day'));
      expect(block, contains('45 min max'));
      expect(block, contains('football Tue 18:00'));
      expect(block, contains('high'));
    });

    test('toMap and fromMap round-trip', () {
      final updated = DateTime(2026, 5, 1, 12);
      final profile = StudentProfileModel(
        studentId: 'stu-1',
        goals: ['g1'],
        preferredMethods: ['visual'],
        workloadLimitMinutesPerDay: 90,
        maxSessionMinutes: 30,
        commitments: ['exam 2026-06-01'],
        fatigueLevel: 'medium',
        updatedAt: updated,
        summaryCount: 3,
      );
      final restored = StudentProfileModel.fromMap(profile.toMap());
      expect(restored.studentId, 'stu-1');
      expect(restored.goals, ['g1']);
      expect(restored.preferredMethods, ['visual']);
      expect(restored.workloadLimitMinutesPerDay, 90);
      expect(restored.maxSessionMinutes, 30);
      expect(restored.commitments, ['exam 2026-06-01']);
      expect(restored.fatigueLevel, 'medium');
      expect(restored.summaryCount, 3);
      expect(restored.updatedAt, updated);
    });

    test('fromMap handles missing fields with defaults', () {
      final restored = StudentProfileModel.fromMap({'studentId': 'stu-2'});
      expect(restored.studentId, 'stu-2');
      expect(restored.goals, isEmpty);
      expect(restored.isEmpty, isTrue);
    });

    test('copyWith with no arguments retains every field (behavioral)', () {
      final profile = StudentProfileModel(
        studentId: 'stu-1',
        goals: ['g1'],
        preferredMethods: ['visual'],
        workloadLimitMinutesPerDay: 90,
        maxSessionMinutes: 30,
        commitments: ['exam soon'],
        fatigueLevel: 'medium',
        summaryCount: 3,
      );
      final unchanged = profile.copyWith();
      expect(unchanged.studentId, 'stu-1');
      expect(unchanged.goals, ['g1']);
      expect(unchanged.preferredMethods, ['visual']);
      expect(unchanged.workloadLimitMinutesPerDay, 90);
      expect(unchanged.maxSessionMinutes, 30);
      expect(unchanged.commitments, ['exam soon']);
      expect(unchanged.fatigueLevel, 'medium');
      expect(unchanged.summaryCount, 3);
    });

    test('copyWith can clear nullable fields back to null (behavioral)', () {
      final profile = StudentProfileModel(
        studentId: 'stu-1',
        workloadLimitMinutesPerDay: 90,
        maxSessionMinutes: 30,
        fatigueLevel: 'high',
      );
      final cleared = profile.copyWith(
        maxSessionMinutes: () => 45,
        workloadLimitMinutesPerDay: () => null,
        fatigueLevel: () => null,
      );
      expect(cleared.maxSessionMinutes, 45);
      expect(cleared.workloadLimitMinutesPerDay, isNull);
      expect(cleared.fatigueLevel, isNull);
      // Original is untouched (copyWith does not mutate).
      expect(profile.workloadLimitMinutesPerDay, 90);
      expect(profile.maxSessionMinutes, 30);
      expect(profile.fatigueLevel, 'high');
    });

    test('copyWith overrides provided fields', () {
      final profile = StudentProfileModel.empty('stu-1');
      final updated = profile.copyWith(
        goals: ['g1'],
        workloadLimitMinutesPerDay: () => 60,
        fatigueLevel: () => 'low',
        summaryCount: 1,
      );
      expect(updated.goals, ['g1']);
      expect(updated.workloadLimitMinutesPerDay, 60);
      expect(updated.fatigueLevel, 'low');
      expect(updated.summaryCount, 1);
      expect(updated.studentId, 'stu-1');
    });
  });
}
