import 'package:flutter_test/flutter_test.dart';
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
}
