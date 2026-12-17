import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/errors/spaced_repetition_error_codes.dart';
import 'package:studyking/core/utils/logger.dart';

/// Tolerance window used for strict "due" checks (not for session selection).
/// Questions whose [Question.nextReview] falls within this window before
/// the review cutoff are considered "due" for badge counting but may be
/// excluded from session loading to avoid edge-case thrashing.
/// Set to [Duration.zero] for exact matching.
Duration dueWindowTolerance = Timeouts.hour;

/// Service layer for spaced-repetition reads: due-question queries, practice
/// counts and per-question scheduling lookups.
///
/// SM-2 scheduling has exactly one writer: [MasteryRecorder.recordAttempt].
/// The legacy `updateNextReviewDate` writer was deleted (#1956) because it
/// updated the [Question] store but left `QuestionMasteryState` stale, and
/// due queries read the mastery state.
class SpacedRepetitionService {
  static final Logger _logger = const Logger('SpacedRepetitionService');
  final QuestionRepository _questionRepo;
  final AttemptRepository _attemptRepo;

  SpacedRepetitionService({
    required QuestionRepository questionRepo,
    required AttemptRepository attemptRepo,
  })  : _questionRepo = questionRepo,
        _attemptRepo = attemptRepo;

  /// Get questions due for review based on next_review date.
  /// Uses the global [dueWindowTolerance] as the cutoff precision.
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) async {
    try {
      final reviewDate = asOf ?? DateTime.now();
      final all = _questionRepo.box.values.toList();
      all.sort((a, b) => (a.nextReview ?? reviewDate)
          .compareTo(b.nextReview ?? reviewDate));
      final due =
          all.where((q) => isDue(q.nextReview, reviewDate)).toList();
      return Result.success(due);
    } catch (e) {
      _logger.w('getQuestionsDueForReview failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Check if a question is due for review
  Future<Result<bool>> isQuestionDueForReview(Question question, {DateTime? asOf}) async {
    try {
      final reviewDate = asOf ?? DateTime.now();
      return Result.success(isDue(question.nextReview, reviewDate));
    } catch (e) {
      _logger.w('isQuestionDueForReview failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Shared due predicate behind the review queue, the per-question check and
  /// the dashboard badge: a null [nextReview] means never practiced (due),
  /// otherwise due when past the tolerance-adjusted cutoff.
  static bool isDue(DateTime? nextReview, DateTime reviewDate) {
    if (nextReview == null) return true;
    return nextReview.isBefore(reviewDate.subtract(dueWindowTolerance));
  }

  /// Get questions due for review with proper error handling
  Future<Result<List<Question>>> getQuestionsDue({DateTime? asOf}) async {
    try {
      if (!_questionRepo.isOpen) {
        return Result.failure(SpacedRepetitionErrorCode.boxClosed.name);
      }
      final dueQuestionsResult = await getQuestionsDueForReview(asOf: asOf);
      if (dueQuestionsResult.isFailure) {
        _logger.w('Error getting due questions', dueQuestionsResult.error);
        return Result.failure(dueQuestionsResult.error);
      }
      final dueQuestions = dueQuestionsResult.data ?? [];
      return Result.success(dueQuestions);
    } catch (e) {
      _logger.w('Error getting due questions', e);
      return Result.failure(e.toString());
    }
  }

  /// Get question due history
  Future<Result<List<DateTime>>> getQuestionDueTimes(
      String questionId) async {
    try {
      final attemptResult = await _attemptRepo.get(questionId);
      final attempt = attemptResult.data;
      if (attempt == null) {
        return Result.failure(SpacedRepetitionErrorCode.notFound.name);
      }

      final timestamps = attempt.lastDueDate != null
          ? [attempt.lastDueDate!]
          : <DateTime>[];

      return Result.success(timestamps);
    } catch (e) {
      _logger.w('Error getting question due times', e);
      return Result.failure(e.toString());
    }
  }

  /// Get all practice questions for a subject
  Future<Result<List<Question>>> getPracticeQuestions(
      String subjectId) async {
    try {
      if (!_questionRepo.isOpen) {
        return Result.failure(SpacedRepetitionErrorCode.boxClosed.name);
      }

      final all = _questionRepo.box.values.toList();
      final now = DateTime.now();
      // Never-scheduled questions (nextReview == null, e.g. newly ingested)
      // are practiceable too; only future-scheduled reviews are excluded.
      final practiceQuestions = all.where((q) =>
          (q.nextReview == null || q.nextReview!.isBefore(now)) &&
          q.subjectId == subjectId);

      return Result.success(practiceQuestions.toList());
    } catch (e) {
      _logger.w('Error getting practice questions', e);
      return Result.failure(e.toString());
    }
  }

  /// Practiceable-question counts for many subjects in a single pass over
  /// the question box (#2673).
  ///
  /// Uses exactly the predicate of [getPracticeQuestions] (never-scheduled
  /// or past-due questions), so the counts match what per-subject
  /// `getPracticeQuestions(subjectId).length` returned — at the cost of
  /// one box scan instead of one scan per subject. Every requested
  /// subject appears in the result, with 0 when nothing is due.
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
      List<String> subjectIds) async {
    try {
      if (!_questionRepo.isOpen) {
        return Result.failure(SpacedRepetitionErrorCode.boxClosed.name);
      }

      final wanted = subjectIds.toSet();
      final counts = <String, int>{
        for (final subjectId in wanted) subjectId: 0,
      };
      final now = DateTime.now();
      for (final q in _questionRepo.box.values) {
        if (!wanted.contains(q.subjectId)) continue;
        if (q.nextReview == null || q.nextReview!.isBefore(now)) {
          counts[q.subjectId] = counts[q.subjectId]! + 1;
        }
      }
      return Result.success(counts);
    } catch (e) {
      _logger.w('Error getting practice counts by subject', e);
      return Result.failure(e.toString());
    }
  }

  /// Get topic questions due for tracking
  Future<Result<List<Question>>> getTopicTimeDue(String topicId) async {
    try {
      if (!_questionRepo.isOpen) {
        return Result.failure(SpacedRepetitionErrorCode.boxClosed.name);
      }

      final all = _questionRepo.box.values.toList();
      final topicQuestions = all.where((q) => q.topicId == topicId);

      return Result.success(topicQuestions.toList());
    } catch (e) {
      _logger.w('Error getting topic time due questions', e);
      return Result.failure(e.toString());
    }
  }

  /// Remove questions that are due for review (after completion)
  Future<Result<void>> removeDueQuestions(String questionId) async {
    try {
      final deleteResult = await _questionRepo.delete(questionId);
      if (deleteResult.isFailure) {
        _logger.w(
            'Failed to remove due question $questionId', deleteResult.error);
        return Result.failure(deleteResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Error removing question', e);
      return Result.failure(e.toString());
    }
  }

  /// Get subject due count
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    try {
      if (!_questionRepo.isOpen) {
        return Result.failure(SpacedRepetitionErrorCode.boxClosed.name);
      }

      final all = _questionRepo.box.values.toList();
      final now = DateTime.now();
      final dueCount = all
          .where((q) =>
              q.subjectId == subjectId && isDue(q.nextReview, now))
          .length;

      return Result.success(dueCount);
    } catch (e) {
      _logger.w('Error getting subject due count', e);
      return Result.failure(e.toString());
    }
  }
}
