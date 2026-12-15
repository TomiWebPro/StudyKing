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

  MistakeEntry({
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
  }) async {
    try {
      final allAttemptsResult = await _attemptRepo.getByStudentAndSubject(
        studentId,
        subjectId,
      );
      if (allAttemptsResult.isFailure) {
        _logger.w('Error getting mistakes from session', allAttemptsResult.error);
        return Result.failure(allAttemptsResult.error);
      }
      final allAttempts = allAttemptsResult.data ?? [];

      var incorrectAttempts = allAttempts.where((a) => !a.isCorrect).toList();

      if (after != null) {
        incorrectAttempts = incorrectAttempts.where((a) => a.timestamp.isAfter(after)).toList();
      }

      final mistakes = <MistakeEntry>[];
      final processedQuestions = <String>{};

      for (final attempt in incorrectAttempts) {
        if (processedQuestions.contains(attempt.questionId)) continue;
        processedQuestions.add(attempt.questionId);

        final questionResult = await _questionRepo.get(attempt.questionId);
        if (questionResult.isFailure) {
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
        // Newest-first. Dart's sort is unstable, so break timestamp ties
        // by later position in repository order (later-recorded wins) to
        // keep the outcome deterministic when timestamps are equal.
        final attempts = entry.value.indexed.toList()
          ..sort((a, b) {
            final byTimestamp =
                b.$2.timestamp.compareTo(a.$2.timestamp);
            return byTimestamp != 0 ? byTimestamp : b.$1.compareTo(a.$1);
          });
        final sortedAttempts = attempts.map((e) => e.$2).toList();
        final lastAttempt = sortedAttempts.first;

        // Only a correct answer newer than the newest incorrect attempt
        // clears the mistake. Entries are newest-first, so a correct
        // attempt appears before the first incorrect one only when it is
        // newer than that mistake; an older correct answer (e.g.
        // wrong -> correct -> wrong) must not hide the newer mistake.
        final newestIncorrectIndex =
            sortedAttempts.indexWhere((a) => !a.isCorrect);
        final hasCorrectSinceLastMistake = newestIncorrectIndex > 0;

        if (!lastAttempt.isCorrect && !hasCorrectSinceLastMistake) {
          final questionResult = await _questionRepo.get(entry.key);
          if (questionResult.isFailure) {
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
      }

      return Result.success(pendingMistakes);
    } catch (e) {
      _logger.w('Error getting pending mistakes', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> isQuestionCorrected(String questionId) async {
    try {
      final attemptsResult = await _attemptRepo.getByQuestion(questionId);
      if (attemptsResult.isFailure) {
        _logger.w('Error checking question corrected status', attemptsResult.error);
        return Result.failure(attemptsResult.error);
      }
      final attempts = attemptsResult.data ?? [];
      return Result.success(attempts.any((a) => a.isCorrect));
    } catch (e) {
      _logger.w('Error checking question corrected status', e);
      return Result.failure(e.toString());
    }
  }

  List<Question> extractRedoQuestions(List<MistakeEntry> mistakes) {
    return mistakes.map((m) => m.question).toList();
  }
}
