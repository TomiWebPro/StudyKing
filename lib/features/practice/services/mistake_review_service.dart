import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

class MistakeEntry {
  final Question question;
  final StudentAttempt? attempt;
  final String correctAnswer;
  final String? explanation;

  /// The student's answer when there is no stored [attempt] to read it from
  /// (exam review).
  final String? userAnswer;

  MistakeEntry({
    this.userAnswer,
    required this.question,
    this.attempt,
    required this.correctAnswer,
    this.explanation,
  });

  /// Human-readable concept label for the mistake's question, used by the
  /// review UI to surface which concept the student missed (vision: questions
  /// "linked to topics/syllabi" and "identify weak areas"). Prefers the
  /// human label [Question.topic], falling back to the raw [Question.topicId].
  /// Null when neither is available so the card simply omits the tag.
  String? get conceptLabel {
    if (question.topic != null && question.topic!.isNotEmpty) {
      return question.topic;
    }
    if (question.topicId.isNotEmpty) return question.topicId;
    return null;
  }

  /// Number of already-generated variants linked from [Question.variantIds].
  /// The review UI surfaces this so the student can see that a re-test with
  /// fresh values is available without waiting for generation.
  int get variantCount => question.variantIds.length;
}

class MistakeReviewService {
  static final Logger _logger = const Logger('MistakeReviewService');
  final AttemptRepository _attemptRepo;
  final QuestionRepository _questionRepo;

  MistakeReviewService({
    required AttemptRepository attemptRepo,
    required QuestionRepository questionRepo,
  })  : _attemptRepo = attemptRepo,
        _questionRepo = questionRepo;

  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
    Set<String>? questionIds,
  }) async {
    try {
      // A session can mix subjects, so its own question ids decide what to
      // look up, not its first subject (#4232).
      final allAttemptsResult = questionIds == null
          ? await _attemptRepo.getByStudentAndSubject(studentId, subjectId)
          : await _attemptRepo.getByStudent(studentId);
      if (allAttemptsResult.isFailure) {
        _logger.w('Error getting mistakes from session', allAttemptsResult.error);
        return Result.failure(allAttemptsResult.error);
      }
      final allAttempts = allAttemptsResult.data ?? [];

      var incorrectAttempts = allAttempts
          .where((a) =>
              !a.isCorrect &&
              (questionIds == null || questionIds.contains(a.questionId)))
          .toList();

      if (after != null) {
        incorrectAttempts = incorrectAttempts.where((a) => a.timestamp.isAfter(after)).toList();
      }

      // Newest first, so the latest wrong answer of each question is the one
      // reviewed and a limit keeps the newest mistakes (#1725).
      incorrectAttempts.sort((a, b) => b.timestamp.compareTo(a.timestamp));

      final mistakes = <MistakeEntry>[];
      final processedQuestions = <String>{};

      for (final attempt in incorrectAttempts) {
        if (processedQuestions.contains(attempt.questionId)) continue;
        processedQuestions.add(attempt.questionId);

        final questionResult = await _questionRepo.get(attempt.questionId);
        if (questionResult.isFailure) {
          // A failed read must not silently drop a mistake (#1892).
          _logger.w(
            'Failed to load question ${attempt.questionId} for mistake review',
            questionResult.error,
          );
          return Result.failure(questionResult.error);
        }
        final question = questionResult.data;
        if (question == null) continue;

        mistakes.add(MistakeEntry(
          question: question,
          attempt: attempt,
          correctAnswer: question.markscheme?.correctAnswer ?? '',
          explanation: question.explanation ?? question.markscheme?.explanation,
        ));
      }

      return Result.success(mistakes);
    } catch (e) {
      _logger.w('Error getting mistakes from session', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<MistakeEntry>>> getPendingMistakes({
    required String studentId,
    required String subjectId,
  }) async {
    try {
      final allAttemptsResult = await _attemptRepo.getByStudentAndSubject(
        studentId,
        subjectId,
      );
      if (allAttemptsResult.isFailure) {
        _logger.w('Error getting pending mistakes', allAttemptsResult.error);
        return Result.failure(allAttemptsResult.error);
      }
      final allAttempts = allAttemptsResult.data ?? [];

      final questionLastAttempts = <String, List<StudentAttempt>>{};
      for (final attempt in allAttempts) {
        questionLastAttempts.putIfAbsent(attempt.questionId, () => []);
        questionLastAttempts[attempt.questionId]!.add(attempt);
      }

      final pendingMistakes = <MistakeEntry>[];
      for (final entry in questionLastAttempts.entries) {
        // Newest-first. Dart's sort is unstable, so break timestamp ties by
        // later position in repository order (later-recorded wins) to keep
        // the outcome deterministic when timestamps are equal.
        final attempts = entry.value.indexed.toList()
          ..sort((a, b) {
            final byTimestamp = b.$2.timestamp.compareTo(a.$2.timestamp);
            return byTimestamp != 0 ? byTimestamp : b.$1.compareTo(a.$1);
          });
        entry.value
          ..clear()
          ..addAll(attempts.map((e) => e.$2));

        // A question only counts as corrected when the latest correct attempt
        // is at least as new as the latest wrong attempt: an old correct
        // attempt must not hide a newer mistake (#450). Timestamps are
        // compared directly so the verdict cannot depend on sort order for
        // equal timestamps.
        DateTime? latestWrong;
        DateTime? latestCorrect;
        for (final attempt in entry.value) {
          if (attempt.isCorrect) {
            if (latestCorrect == null ||
                attempt.timestamp.isAfter(latestCorrect)) {
              latestCorrect = attempt.timestamp;
            }
          } else if (latestWrong == null ||
              attempt.timestamp.isAfter(latestWrong)) {
            latestWrong = attempt.timestamp;
          }
        }
        if (latestWrong == null) continue;
        if (latestCorrect != null && !latestCorrect.isBefore(latestWrong)) {
          continue;
        }

        final lastAttempt = entry.value.firstWhere((a) => !a.isCorrect);

        final questionResult = await _questionRepo.get(entry.key);
        if (questionResult.isFailure) {
          // A failed read must not silently drop a pending mistake (#1892).
          _logger.w(
            'Failed to load question ${entry.key} for pending mistake review',
            questionResult.error,
          );
          return Result.failure(questionResult.error);
        }
        final question = questionResult.data;
        if (question == null) continue;

        pendingMistakes.add(MistakeEntry(
          question: question,
          attempt: lastAttempt,
          correctAnswer: question.markscheme?.correctAnswer ?? '',
          explanation: question.explanation ?? question.markscheme?.explanation,
        ));
      }

      return Result.success(pendingMistakes);
    } catch (e) {
      _logger.w('Error getting pending mistakes', e);
      return Result.failure(e.toString());
    }
  }

  /// Whether [studentId] has ever answered [questionId] correctly.
  ///
  /// Scoped to the student: another student's correct attempt on the same
  /// question must not mark this student's mistake as corrected (the attempt
  /// repository filters by question only).
  Future<Result<bool>> isQuestionCorrected(
    String questionId, {
    required String studentId,
  }) async {
    try {
      final attemptsResult = await _attemptRepo.getByQuestion(questionId);
      if (attemptsResult.isFailure) {
        _logger.w('Error checking question corrected status', attemptsResult.error);
        return Result.failure(attemptsResult.error);
      }
      final attempts = attemptsResult.data ?? [];
      return Result.success(
        attempts.any((a) => a.studentId == studentId && a.isCorrect),
      );
    } catch (e) {
      _logger.w('Error checking question corrected status', e);
      return Result.failure(e.toString());
    }
  }

  List<Question> extractRedoQuestions(List<MistakeEntry> mistakes) {
    return mistakes.map((m) => m.question).toList();
  }
}
