import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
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
  final reported = reportedResult.requireData(
    logger: _lessonFeedbackLogger,
    context: 'Failed to load reported feedback for review',
  );
  final allResult = await repo.getAll();
  final lowRated = allResult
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

final reportedLessonFeedbackProvider =
    FutureProvider.autoDispose<List<LessonFeedbackModel>>((ref) async {
  final repo = ref.watch(lessonFeedbackRepositoryProvider);
  final result = await repo.getReported();
  return result.requireData(
    logger: _lessonFeedbackLogger,
    context: 'Failed to load reported lesson feedback',
  );
});
