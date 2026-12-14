import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';
import 'package:studyking/core/data/repositories/student_profile_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/student_profile_providers.dart';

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
}

void main() {
  group('student_profile_providers', () {
    test('repository provider returns a repository instance', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final repo = container.read(studentProfileRepositoryProvider);
      expect(repo, isA<StudentProfileRepository>());
    });

    test('service provider is singleton (behavioral)', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final a = container.read(studentProfileServiceProvider);
      final b = container.read(studentProfileServiceProvider);
      expect(a, same(b));
    });

    test('behavioral: overridden repo is used by the service', () async {
      final fakeRepo = _FakeStudentProfileRepository();
      final container = ProviderContainer(
        overrides: [
          studentProfileRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(studentProfileServiceProvider);
      final updated = await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Biology in 30 days.',
      );
      expect(updated.isSuccess, isTrue);
      expect(updated.data!.goals, isNotEmpty);

      // The same fake repo instance now holds the evolved profile.
      final loaded = await fakeRepo.getProfile('stu-1');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNotNull);
      expect(loaded.data!.goals, contains(updated.data!.goals.first));
    });

    test('behavioral: service degrades to null block when empty', () async {
      final fakeRepo = _FakeStudentProfileRepository();
      final container = ProviderContainer(
        overrides: [
          studentProfileRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      final service = container.read(studentProfileServiceProvider);
      final profile = await service.getProfile('nobody');
      expect(profile.isSuccess, isTrue);
      expect(profile.data, isNull);
      final block = service.buildPromptBlock(profile.data);
      expect(block.isSuccess, isTrue);
      expect(block.data, isNull);
    });
  });
}
