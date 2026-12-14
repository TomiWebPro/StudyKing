import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/adapters/student_profile_adapter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';
import 'package:studyking/core/data/repositories/student_profile_repository.dart';
import 'package:studyking/core/errors/result.dart';

class _FakeStudentProfileRepository extends StudentProfileRepository {
  final Map<String, StudentProfileModel> _store = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    return Result.success(_store[studentId]);
  }

  @override
  Future<Result<void>> saveProfile(StudentProfileModel profile) async {
    _store[profile.studentId] = profile;
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearProfile(String studentId) async {
    _store.remove(studentId);
    return Result.success(null);
  }
}

class _FailingStudentProfileRepository extends StudentProfileRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    return Result.failure('simulated read failure');
  }

  @override
  Future<Result<void>> saveProfile(StudentProfileModel profile) async {
    return Result.failure('simulated save failure');
  }
}

void main() {
  group('StudentProfileRepository (fake-backed contract)', () {
    test('save then get returns stored profile (behavioral)', () async {
      final repo = _FakeStudentProfileRepository();
      await repo.init();
      final profile = StudentProfileModel(
        studentId: 'stu-1',
        goals: ['learn chemistry in 180 days'],
        workloadLimitMinutesPerDay: 120,
      );
      final save = await repo.saveProfile(profile);
      expect(save.isSuccess, isTrue);

      final loaded = await repo.getProfile('stu-1');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNotNull);
      expect(loaded.data!.goals, contains('learn chemistry in 180 days'));
      expect(loaded.data!.workloadLimitMinutesPerDay, 120);
    });

    test('get returns success null for unknown student', () async {
      final repo = _FakeStudentProfileRepository();
      final loaded = await repo.getProfile('unknown');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNull);
    });

    test('clear removes stored profile', () async {
      final repo = _FakeStudentProfileRepository();
      await repo.saveProfile(StudentProfileModel.empty('stu-1'));
      final cleared = await repo.clearProfile('stu-1');
      expect(cleared.isSuccess, isTrue);
      final loaded = await repo.getProfile('stu-1');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNull);
    });

    test('failure propagates as Result.failure', () async {
      final repo = _FailingStudentProfileRepository();
      final loaded = await repo.getProfile('stu-1');
      expect(loaded.isFailure, isTrue);
      final saved = await repo.saveProfile(StudentProfileModel.empty('stu-1'));
      expect(saved.isFailure, isTrue);
    });
  });

  group('StudentProfileRepository (real Hive)', () {
    late String hivePath;
    late StudentProfileRepository repository;

    setUpAll(() {
      if (!Hive.isAdapterRegistered(StudentProfileAdapter().typeId)) {
        Hive.registerAdapter(StudentProfileAdapter());
      }
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('sp_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      repository = StudentProfileRepository();
    });

    tearDown(() async {
      if (Hive.isBoxOpen(HiveBoxNames.studentProfiles)) {
        await Hive.box<StudentProfileModel>(HiveBoxNames.studentProfiles)
            .close();
      }
      await Hive.deleteBoxFromDisk(HiveBoxNames.studentProfiles);
      await Hive.close();
      await Directory(hivePath).delete(recursive: true);
    });

    test('get/save/clear fail as Result.failure when box is not open (behavioral)',
        () async {
      final loaded = await repository.getProfile('stu-1');
      expect(loaded.isFailure, isTrue);
      expect(loaded.error, isNotNull);

      final saved =
          await repository.saveProfile(StudentProfileModel.empty('stu-1'));
      expect(saved.isFailure, isTrue);

      final cleared = await repository.clearProfile('stu-1');
      expect(cleared.isFailure, isTrue);
    });

    test('init then save/get/clear round-trips through the real box (behavioral)',
        () async {
      final init = await repository.init();
      expect(init.isSuccess, isTrue);

      final profile = StudentProfileModel(
        studentId: 'stu-1',
        goals: ['learn chemistry in 180 days'],
        preferredMethods: ['visual'],
        workloadLimitMinutesPerDay: 120,
        maxSessionMinutes: 45,
        commitments: ['football Tue 18:00'],
        fatigueLevel: 'high',
        summaryCount: 2,
      );
      final saved = await repository.saveProfile(profile);
      expect(saved.isSuccess, isTrue);

      final loaded = await repository.getProfile('stu-1');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNotNull);
      expect(loaded.data!.studentId, 'stu-1');
      expect(loaded.data!.goals, ['learn chemistry in 180 days']);
      expect(loaded.data!.preferredMethods, ['visual']);
      expect(loaded.data!.workloadLimitMinutesPerDay, 120);
      expect(loaded.data!.maxSessionMinutes, 45);
      expect(loaded.data!.commitments, ['football Tue 18:00']);
      expect(loaded.data!.fatigueLevel, 'high');
      expect(loaded.data!.summaryCount, 2);

      final unknown = await repository.getProfile('unknown-student');
      expect(unknown.isSuccess, isTrue);
      expect(unknown.data, isNull);

      final cleared = await repository.clearProfile('stu-1');
      expect(cleared.isSuccess, isTrue);
      final afterClear = await repository.getProfile('stu-1');
      expect(afterClear.isSuccess, isTrue);
      expect(afterClear.data, isNull);
    });
  });
}
