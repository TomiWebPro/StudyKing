import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/repositories/student_profile_repository.dart';
import 'package:studyking/core/services/student_profile_service.dart';

final studentProfileRepositoryProvider =
    Provider<StudentProfileRepository>((ref) {
  return StudentProfileRepository();
});

final studentProfileServiceProvider = Provider<StudentProfileService>((ref) {
  final repository = ref.watch(studentProfileRepositoryProvider);
  return StudentProfileService(repository: repository);
});
