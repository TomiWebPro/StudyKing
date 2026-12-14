import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class StudentProfileRepository extends Repository<StudentProfileModel> {
  static final Logger _logger = const Logger('StudentProfileRepository');

  StudentProfileRepository() : super(boxName: HiveBoxNames.studentProfiles);

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.studentProfiles);
    }, context: 'StudentProfileRepository.init');
  }

  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    final result = await get(studentId);
    if (result.isFailure) {
      _logger.w('Failed to load student profile for $studentId', result.error);
      return Result.failure(result.error ?? 'Failed to load student profile');
    }
    return Result.success(result.data);
  }

  Future<Result<void>> saveProfile(StudentProfileModel profile) async {
    final result = await put(profile.studentId, profile);
    if (result.isFailure) {
      _logger.w(
          'Failed to save student profile for ${profile.studentId}',
          result.error);
      return Result.failure(result.error ?? 'Failed to save student profile');
    }
    return Result.success(null);
  }

  Future<Result<void>> clearProfile(String studentId) async {
    final result = await delete(studentId);
    if (result.isFailure) {
      _logger.w(
          'Failed to clear student profile for $studentId', result.error);
      return Result.failure(result.error ?? 'Failed to clear student profile');
    }
    return Result.success(null);
  }
}
