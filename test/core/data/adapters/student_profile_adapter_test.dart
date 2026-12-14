import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/adapters/student_profile_adapter.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';

late String _hivePath;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('sp_adapter_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    if (!Hive.isAdapterRegistered(StudentProfileAdapter().typeId)) {
      Hive.registerAdapter(StudentProfileAdapter());
    }
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('StudentProfileAdapter', () {
    test('typeId is 46', () => expect(StudentProfileAdapter().typeId, 46));

    test('hashCode and equality', () {
      expect(StudentProfileAdapter().hashCode,
          StudentProfileAdapter().hashCode);
      expect(StudentProfileAdapter() == StudentProfileAdapter(), isTrue);
      expect(StudentProfileAdapter() == Object(), isFalse);
    });

    test('write/read round-trip preserves all fields', () async {
      final box = await Hive.openBox<StudentProfileModel>('sp_rt');
      final updated = DateTime(2026, 5, 1, 12);
      final profile = StudentProfileModel(
        studentId: 'stu-1',
        goals: ['learn chemistry in 180 days'],
        preferredMethods: ['visual'],
        workloadLimitMinutesPerDay: 120,
        maxSessionMinutes: 45,
        commitments: ['football Tue 18:00'],
        fatigueLevel: 'high',
        updatedAt: updated,
        summaryCount: 2,
      );
      await box.put('stu-1', profile);
      final restored = box.get('stu-1')!;
      expect(restored.studentId, 'stu-1');
      expect(restored.goals, ['learn chemistry in 180 days']);
      expect(restored.preferredMethods, ['visual']);
      expect(restored.workloadLimitMinutesPerDay, 120);
      expect(restored.maxSessionMinutes, 45);
      expect(restored.commitments, ['football Tue 18:00']);
      expect(restored.fatigueLevel, 'high');
      expect(restored.updatedAt, updated);
      expect(restored.summaryCount, 2);
      await box.close();
    });

    test('read() deserializes from disk after close and reopen (behavioral)', () async {
      // box.get() right after put() returns the cached in-memory object and
      // never calls adapter.read(); closing and reopening the box forces
      // Hive to deserialize via read() so every field branch executes.
      var box = await Hive.openBox<StudentProfileModel>('sp_reopen');
      final updated = DateTime(2026, 6, 2, 9, 30);
      await box.put(
        'stu-9',
        StudentProfileModel(
          studentId: 'stu-9',
          goals: ['learn biology in 90 days'],
          preferredMethods: ['visual', 'practice'],
          workloadLimitMinutesPerDay: 60,
          maxSessionMinutes: 30,
          commitments: ['exam 2026-07-01'],
          fatigueLevel: 'medium',
          updatedAt: updated,
          summaryCount: 4,
        ),
      );
      await box.close();

      box = await Hive.openBox<StudentProfileModel>('sp_reopen');
      final restored = box.get('stu-9')!;
      expect(restored.studentId, 'stu-9');
      expect(restored.goals, ['learn biology in 90 days']);
      expect(restored.preferredMethods, ['visual', 'practice']);
      expect(restored.workloadLimitMinutesPerDay, 60);
      expect(restored.maxSessionMinutes, 30);
      expect(restored.commitments, ['exam 2026-07-01']);
      expect(restored.fatigueLevel, 'medium');
      expect(restored.updatedAt, updated);
      expect(restored.summaryCount, 4);
      await box.close();
    });

    test('read() applies defaults for empty profile after reopen', () async {
      var box = await Hive.openBox<StudentProfileModel>('sp_reopen_empty');
      await box.put('stu-10', StudentProfileModel.empty('stu-10'));
      await box.close();

      box = await Hive.openBox<StudentProfileModel>('sp_reopen_empty');
      final restored = box.get('stu-10')!;
      expect(restored.studentId, 'stu-10');
      expect(restored.goals, isEmpty);
      expect(restored.preferredMethods, isEmpty);
      expect(restored.commitments, isEmpty);
      expect(restored.workloadLimitMinutesPerDay, isNull);
      expect(restored.fatigueLevel, isNull);
      expect(restored.summaryCount, 0);
      expect(restored.isEmpty, isTrue);
      await box.close();
    });

    test('write/read with defaults', () async {
      final box = await Hive.openBox<StudentProfileModel>('sp_def');
      final profile = StudentProfileModel.empty('stu-2');
      await box.put('stu-2', profile);
      final restored = box.get('stu-2')!;
      expect(restored.studentId, 'stu-2');
      expect(restored.goals, isEmpty);
      expect(restored.isEmpty, isTrue);
      await box.close();
    });
  });
}
