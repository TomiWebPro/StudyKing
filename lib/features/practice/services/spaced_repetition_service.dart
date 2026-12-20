import 'dart:convert';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/errors/spaced_repetition_error_codes.dart';
import 'package:studyking/core/utils/logger.dart';

/// Tolerance window used for strict "due" checks (not for session selection).
/// Questions whose [Question.nextReview] falls within this window before
/// the review cutoff are considered "due" for badge counting but may be
/// excluded from session loading to avoid edge-case thrashing.
/// Set to [Duration.zero] for exact matching.
Duration dueWindowTolerance = Timeouts.hour;

/// Service layer for spaced repetition logic.
/// Uses [SpacedRepetitionEngine] (proper SM-2) for all interval calculations.
class SpacedRepetitionService {
  static final Logger _logger = const Logger('SpacedRepetitionService');
  final QuestionRepository _questionRepo;
  final AttemptRepository _attemptRepo;
  final SpacedRepetitionEngine _srEngine;

  /// SR configuration injected from the typed settings state. Callbacks (not
  /// values) so a change is honored by the next call without rebuilding the
  /// service; defaults match [SrConfig] for tests and bare construction.
  final int Function() _dailyReviewLimit;
  final int Function() _minIntervalDays;
  final int Function() _maxIntervalDays;

  SpacedRepetitionService({
    required QuestionRepository questionRepo,
    required AttemptRepository attemptRepo,
    SpacedRepetitionEngine? srEngine,
    int Function()? dailyReviewLimit,
    int Function()? minIntervalDays,
    int Function()? maxIntervalDays,
  })  : _questionRepo = questionRepo,
        _attemptRepo = attemptRepo,
        _srEngine = srEngine ?? SpacedRepetitionEngine(),
        _dailyReviewLimit =
            dailyReviewLimit ?? (() => SrConfig.defaultDailyReviewLimit),
        _minIntervalDays =
            minIntervalDays ?? (() => SrConfig.defaultMinIntervalDays),
        _maxIntervalDays =
            maxIntervalDays ?? (() => SrConfig.defaultMaxIntervalDays);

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
      // Daily review cap (0 = unlimited): keeps the most-overdue items.
      final limit = _dailyReviewLimit();
      if (limit > 0 && due.length > limit) {
        return Result.success(due.sublist(0, limit));
      }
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

  /// Update next_review date for a question using SM-2 engine.
  /// Maps masteryLevel (0.0–1.0) to an SM-2 grade and delegates to
  /// [SpacedRepetitionEngine.scheduleReview] for proper interval calculation.
  /// Stores serialized SM-2 state on the [Question] for progressive tracking.
  ///
  /// Prefer calling [MasteryRecorder.recordAttempt] instead, which preserves
  /// the user's full confidence rating through [SpacedRepetitionEngine.mapConfidenceToGrade].
  /// This method uses a simplified masteryLevel → grade mapping that discards
  /// nuanced confidence data.
  Future<Result<void>> updateNextReviewDate(
      String questionId, double masteryLevel) async {
    try {
      final questionResult = (await _questionRepo.get(questionId)).resolveRead(
        onMissing: () => SpacedRepetitionErrorCode.notFound.name,
        logger: _logger,
        context: 'Failed to read question $questionId for next-review update',
      );
      if (questionResult.isFailure) {
        return Result.failure(
          questionResult.error,
          errorKind: questionResult.errorKind,
        );
      }
      final question = questionResult.data!;

      final grade = _masteryLevelToGrade(masteryLevel);
      final srData = _deserializeSrData(question.srDataJson);

      final srResult = _srEngine.scheduleReview(
        questionId: questionId,
        grade: grade,
        currentData: srData,
        minInterval: Duration(days: _minIntervalDays()),
        maxInterval: Duration(days: _maxIntervalDays()),
      );

      final updated = question.copyWith(
        nextReview: srResult.nextReview,
        srDataJson: _serializeSrData(srResult.updatedData),
      );
      final saveResult = await _questionRepo.save(questionId, updated);
      if (saveResult.isFailure) {
        _logger.w(
            'Failed to persist next-review date for $questionId',
            saveResult.error);
        return Result.failure(saveResult.error);
      }

      return Result.success(null);
    } catch (e) {
      _logger.w('Error updating next review date', e);
      return Result.failure(e.toString());
    }
  }

  /// Binary masteryLevel (0.8/0.2) loses confidence nuance.
  @Deprecated('Use SpacedRepetitionEngine.mapConfidenceToGrade via MasteryRecorder instead')
  int _masteryLevelToGrade(double masteryLevel) {
    if (masteryLevel >= 0.9) return 5;
    if (masteryLevel >= 0.7) return 4;
    if (masteryLevel >= 0.5) return 3;
    if (masteryLevel >= 0.3) return 2;
    return 1;
  }

  QuestionSRData _deserializeSrData(String? json) {
    if (json == null || json.isEmpty) return const QuestionSRData();
    try {
      return QuestionSRData.fromJson(jsonDecode(json) as Map<String, dynamic>);
    } catch (e) {
      _logger.w('Error deserializing SR data', e);
      return const QuestionSRData();
    }
  }

  String _serializeSrData(QuestionSRData data) =>
      jsonEncode(data.toJson());

  /// Get question due history.
  ///
  /// Attempts are stored under their own attempt id (a v4 uuid generated by
  /// `MasteryRecorder`), never under the question id, so they must be looked
  /// up by question id — never by attempt-box key.
  Future<Result<List<DateTime>>> getQuestionDueTimes(
      String questionId) async {
    try {
      final attemptsResult = await _attemptRepo.getByQuestion(questionId);
      if (attemptsResult.isFailure) {
        _logger.w(
            'Error reading attempts for question $questionId',
            attemptsResult.error);
        return Result.failure(attemptsResult.error);
      }
      final attempts = attemptsResult.data;
      if (attempts == null || attempts.isEmpty) {
        return Result.failure(SpacedRepetitionErrorCode.notFound.name);
      }

      final timestamps = attempts
          .map((attempt) => attempt.lastDueDate)
          .whereType<DateTime>()
          .toList()
        ..sort();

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

  /// Clear the review state of a question after its due review completes.
  ///
  /// The question itself (text, markscheme, variant links, ...) is kept; only
  /// [Question.nextReview] and the serialized SM-2 state are reset, so the
  /// question re-enters the normal practice pool instead of being deleted
  /// from the bank.
  Future<Result<void>> removeDueQuestions(String questionId) async {
    try {
      final questionResult = await _questionRepo.get(questionId);
      if (questionResult.isFailure) {
        _logger.w(
            'Failed to read due question $questionId', questionResult.error);
        return Result.failure(questionResult.error);
      }
      final question = questionResult.data;
      if (question == null) {
        return Result.failure(SpacedRepetitionErrorCode.notFound.name);
      }

      final updated = question.copyWith(
        clearNextReview: true,
        clearSrData: true,
      );
      final saveResult = await _questionRepo.save(questionId, updated);
      if (saveResult.isFailure) {
        _logger.w(
            'Failed to reset review state for $questionId', saveResult.error);
        return Result.failure(saveResult.error);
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
