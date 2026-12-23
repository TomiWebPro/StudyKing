import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdProvider, studentIdValueProvider;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/teaching/services/feedback_analyzer.dart';

/// Resolves the active student id for student-scoped feedback reads.
/// Watches [studentIdValueProvider] so the provider rebuilds when the
/// async [studentIdProvider] resolves, and awaits the future when the
/// synchronous value is still empty on the first read. An empty id is
/// fail-closed: scoped queries match no student's rows.
Future<String> _activeStudentId(Ref ref) async {
  var studentId = ref.watch(studentIdValueProvider);
  if (studentId.isEmpty) {
    studentId = await ref.read(studentIdProvider.future);
  }
  return studentId;
}

final _lessonFeedbackLogger = const Logger('LessonFeedbackProviders');

final lessonFeedbackRepositoryProvider =
    Provider<LessonFeedbackRepository>((ref) {
  return LessonFeedbackRepository();
});

final feedbackAnalyzerProvider = Provider<FeedbackAnalyzer>((ref) {
  return FeedbackAnalyzer(ref.watch(lessonFeedbackRepositoryProvider));
});

/// Feedback items the mentor/dashboard should treat as needing review:
/// anything reported as incorrect, or rated 2 stars or below, scoped to
/// the active student (#2818) so a profile switch can never surface
/// another student's feedback.
final lessonFeedbackNeedsReviewProvider =
    FutureProvider.autoDispose<List<LessonFeedbackModel>>((ref) async {
  final repo = ref.watch(lessonFeedbackRepositoryProvider);
  final studentId = await _activeStudentId(ref);
  final reportedResult = await repo.getReportedByStudent(studentId);
  final reported = reportedResult.requireData(
    logger: _lessonFeedbackLogger,
    context: 'Failed to load reported feedback for review',
  );
  final byStudentResult = await repo.getByStudent(studentId);
  final lowRated = byStudentResult
      .requireData(
        logger: _lessonFeedbackLogger,
        context: 'Failed to load all feedback for review',
      )
      .where((f) => f.starRating > 0 && f.starRating <= 2)
      .toList();
  final seen = <String>{};
  final merged = <LessonFeedbackModel>[
    ...reported,
    ...lowRated,
  ].where((f) => seen.add(f.id)).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return merged;
});

/// Reported feedback for the active student only (#2818). The unscoped
/// `LessonFeedbackRepository.getReported()` remains available for an
/// explicit global/admin view, but the user-facing panels must never
/// use it as their default source.
final reportedLessonFeedbackProvider =
    FutureProvider.autoDispose<List<LessonFeedbackModel>>((ref) async {
  final repo = ref.watch(lessonFeedbackRepositoryProvider);
  final studentId = await _activeStudentId(ref);
  final result = await repo.getReportedByStudent(studentId);
  return result.requireData(
    logger: _lessonFeedbackLogger,
    context: 'Failed to load reported lesson feedback',
  );
});
