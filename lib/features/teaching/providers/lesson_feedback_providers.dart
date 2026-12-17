import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/teaching/services/feedback_analyzer.dart';

final _lessonFeedbackLogger = const Logger('LessonFeedbackProviders');

final lessonFeedbackRepositoryProvider =
    Provider<LessonFeedbackRepository>((ref) {
  return LessonFeedbackRepository();
});

final feedbackAnalyzerProvider = Provider<FeedbackAnalyzer>((ref) {
  return FeedbackAnalyzer(ref.watch(lessonFeedbackRepositoryProvider));
});

/// Feedback items the mentor/dashboard should treat as needing review:
/// anything reported as incorrect, or rated 2 stars or below.
final lessonFeedbackNeedsReviewProvider =
    FutureProvider.autoDispose<List<LessonFeedbackModel>>((ref) async {
  final repo = ref.watch(lessonFeedbackRepositoryProvider);
  final reportedResult = await repo.getReported();
  if (reportedResult.isFailure) {
    _lessonFeedbackLogger.w(
      'Failed to load reported feedback for review: ${reportedResult.error}',
    );
    throw StateError(
      reportedResult.error ?? 'Failed to load reported feedback',
    );
  }
  final reported = reportedResult.data ?? [];
  final allResult = await repo.getAll();
  if (allResult.isFailure) {
    _lessonFeedbackLogger.w(
      'Failed to load all feedback for review: ${allResult.error}',
    );
    throw StateError(allResult.error ?? 'Failed to load feedback');
  }
  final lowRated = (allResult.data ?? [])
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

final reportedLessonFeedbackProvider =
    FutureProvider.autoDispose<List<LessonFeedbackModel>>((ref) async {
  final repo = ref.watch(lessonFeedbackRepositoryProvider);
  final result = await repo.getReported();
  if (result.isFailure) {
    _lessonFeedbackLogger.w(
      'Failed to load reported lesson feedback: ${result.error}',
    );
    throw StateError(result.error ?? 'Failed to load reported feedback');
  }
  return result.data ?? [];
});
