import 'dart:convert';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

class RichAttemptOutcome {
  final bool isCorrect;
  final bool needsManualReview;
  final double? score;
  final String? feedback;

  const RichAttemptOutcome({
    required this.isCorrect,
    required this.needsManualReview,
    this.score,
    this.feedback,
  });
}

class MasteryRecorder {
  static final Logger _logger = const Logger('MasteryRecorder');
  final MasteryGraphService _masteryGraphService;
  final SpacedRepetitionEngine _srEngine;
  final AttemptRepository _attemptRepo;
  final QuestionRepository _questionRepo;
  final LlmAnswerEvaluator? _evaluator;

  MasteryRecorder({
    required MasteryGraphService masteryGraphService,
    required SpacedRepetitionEngine srEngine,
    required AttemptRepository attemptRepo,
    required QuestionRepository questionRepo,
    LlmAnswerEvaluator? evaluator,
  })  : _masteryGraphService = masteryGraphService,
        _srEngine = srEngine,
        _attemptRepo = attemptRepo,
        _questionRepo = questionRepo,
        _evaluator = evaluator;

  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
  }) async {
    return _persistAttempt(
      studentId: studentId,
      questionId: questionId,
      subjectId: subjectId,
      topicId: topicId,
      isCorrect: isCorrect,
      timeSpentMs: timeSpentMs,
      confidence: confidence,
      userAnswer: userAnswer,
      timestamp: timestamp,
    );
  }

  /// Updates the confidence stored on the student's most recent attempt
  /// for [questionId] in place. Used when the student changes their
  /// confidence rating after submitting (#2173): the attempt row is
  /// corrected without re-recording, so SM-2 scheduling and mastery
  /// counters are not advanced a second time for the same answer.
  Future<Result<void>> updateAttemptConfidence({
    required String studentId,
    required String questionId,
    required int confidence,
  }) async {
    try {
      final attemptsResult = await _attemptRepo.getByQuestion(questionId);
      if (attemptsResult.isFailure) {
        _logger.w(
          'Failed to load attempts to update confidence for question $questionId',
          attemptsResult.error,
        );
        return Result.failure(attemptsResult.error);
      }
      final candidates = (attemptsResult.data ?? [])
          .where((attempt) => attempt.studentId == studentId)
          .toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      if (candidates.isEmpty) {
        return Result.failure(
          'No stored attempt to update for question $questionId',
        );
      }
      final latest = candidates.first;
      if (latest.confidence == confidence) return Result.success(null);
      final saveResult = await _attemptRepo.create(
        latest.copyWith(confidence: confidence),
      );
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to update stored attempt confidence for question $questionId',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to update attempt confidence', e);
      return Result.failure(e.toString());
    }
  }

  /// Records an attempt for a rich question type (graph drawing, file upload,
  /// audio recording). The answer is graded by the injected [LlmAnswerEvaluator]
  /// when available. When the evaluator is unavailable or returns a low-confidence
  /// result, the attempt is flagged for manual review rather than graded: no
  /// attempt, SM-2, question-mastery or topic-mastery state is persisted for a
  /// manual-review outcome — only the outcome (with `needsManualReview` and
  /// feedback) is returned so the UI can route it to a reviewer. Returns a
  /// [RichAttemptOutcome] describing the result.
  Future<Result<RichAttemptOutcome>> recordRichAttempt({
    required String studentId,
    required Question question,
    required String userAnswer,
    required int timeSpentMs,
    required int confidence,
    DateTime? timestamp,
  }) async {
    final type = question.type;
    if (!_isRichType(type)) {
      return Result.failure('recordRichAttempt called for non-rich type: ${type.name}');
    }

    EvaluationResult evaluation;
    if (_evaluator != null) {
      final evalResult = await _evaluateRich(type, userAnswer, question.markscheme);
      if (evalResult.isSuccess) {
        evaluation = evalResult.data!;
      } else {
        _logger.w('Rich evaluation unavailable; flagging manual review', evalResult.error);
        evaluation = EvaluationResult(
          isCorrect: false,
          score: 0.0,
          feedback: 'Evaluation unavailable; flagged for manual review.',
          needsManualReview: true,
        );
      }
    } else {
      _logger.w('No evaluator configured; rich answer flagged for manual review');
      evaluation = EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: 'No automated evaluation available; flagged for manual review.',
        needsManualReview: true,
      );
    }

    // Manual-review outcomes were never actually graded (evaluator
    // unavailable/failed, or low confidence): persisting them would record
    // a graded attempt and mutate SM-2/mastery from a synthetic verdict.
    // Return the outcome untouched instead.
    if (evaluation.needsManualReview) {
      _logger.w(
        'Rich attempt flagged for manual review; skipping attempt/SM-2/mastery persistence for question ${question.id}',
      );
      return Result.success(RichAttemptOutcome(
        isCorrect: evaluation.isCorrect,
        needsManualReview: true,
        score: evaluation.score,
        feedback: evaluation.feedback,
      ));
    }

    final recordResult = await _persistAttempt(
      studentId: studentId,
      questionId: question.id,
      subjectId: question.subjectId,
      topicId: question.topicId,
      isCorrect: evaluation.isCorrect,
      timeSpentMs: timeSpentMs,
      confidence: confidence,
      userAnswer: userAnswer,
      timestamp: timestamp,
    );
    if (recordResult.isFailure) {
      return Result.failure(recordResult.error);
    }

    return Result.success(RichAttemptOutcome(
      isCorrect: evaluation.isCorrect,
      needsManualReview: evaluation.needsManualReview,
      score: evaluation.score,
      feedback: evaluation.feedback,
    ));
  }

  bool _isRichType(QuestionType type) =>
      type == QuestionType.graphDrawing ||
      type == QuestionType.fileUpload ||
      type == QuestionType.audioRecording;

  Future<Result<EvaluationResult>> _evaluateRich(
    QuestionType type,
    String userAnswer,
    Markscheme? markscheme,
  ) {
    switch (type) {
      case QuestionType.graphDrawing:
        return _evaluator!.evaluateGraphDrawing(userAnswer, markscheme);
      case QuestionType.fileUpload:
        return _evaluator!.evaluateFileUpload(userAnswer, markscheme);
      case QuestionType.audioRecording:
        return _evaluator!.evaluateAudioRecording(userAnswer, markscheme);
      default:
        return Future.value(Result<EvaluationResult>.failure('Not a rich question type'));
    }
  }

  Future<Result<void>> _persistAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
  }) async {
    final now = timestamp ?? DateTime.now();
    StudentAttempt? attempt;

    try {
      final questionResult = await _questionRepo.get(questionId);
      final question = questionResult.data;
      if (question == null) {
        return Result.failure('Question_not_found: $questionId');
      }

      final grade = _srEngine.mapConfidenceToGrade(
        isCorrect: isCorrect,
        confidence: confidence,
      );
      final currentSrData = _deserializeSrData(question.srDataJson);
      final srResult = _srEngine.scheduleReview(
        questionId: questionId,
        grade: grade,
        currentData: currentSrData,
        now: now,
      );

      attempt = StudentAttempt(
        id: '${questionId}_${now.millisecondsSinceEpoch}',
        studentId: studentId,
        questionId: questionId,
        subjectId: subjectId,
        isCorrect: isCorrect,
        timeSpentMs: timeSpentMs,
        confidence: confidence,
        timestamp: now,
        userAnswer: userAnswer,
      );
      final attemptResult = await _attemptRepo.create(attempt);
      if (attemptResult.isFailure) {
        _logger.w(
          'Failed to persist attempt for question $questionId',
          attemptResult.error,
        );
        return Result.failure(attemptResult.error);
      }

      // Save the SM-2 payload before the mastery graph write. If this
      // save fails, no mastery state has been touched yet, so deleting
      // the just-created attempt makes the failure fully retry-safe.
      final updatedQuestion = question.copyWith(
        nextReview: srResult.nextReview,
        srDataJson: _serializeSrData(srResult.updatedData),
      );
      final questionSaveResult = await _questionRepo.save(
        questionId,
        updatedQuestion,
      );
      if (questionSaveResult.isFailure) {
        _logger.w(
          'Failed to update spaced-repetition data for question $questionId',
          questionSaveResult.error,
        );
        if (await _deleteAttempt(attempt.id)) {
          return Result.failure(questionSaveResult.error);
        }
        // Compensation failed: the attempt is persisted, so report
        // success rather than inviting a retry that stores it twice.
        _logger.w(
          'Attempt for question $questionId persisted but spaced-repetition save failed and compensation delete failed; treating attempt as unit of success',
          questionSaveResult.error,
        );
        return Result.success(null);
      }

      // Single authoritative mastery write: the graph service applies
      // the topic and question updates (including the SM-2 next review)
      // exactly once for this answer.
      final masteryResult = await _masteryGraphService.recordAttempt(
        studentId: studentId,
        topicId: topicId,
        questionId: questionId,
        isCorrect: isCorrect,
        confidence: confidence,
        timeSpentMs: timeSpentMs,
        subjectId: subjectId,
        sm2NextReview: srResult.nextReview,
        now: now,
      );
      if (masteryResult.isFailure) {
        _logger.w(
          'MasteryGraphService.recordAttempt failed: ${masteryResult.error}',
        );
        final deleted = await _deleteAttempt(attempt.id);
        final restoredResult = await _questionRepo.save(questionId, question);
        if (deleted && restoredResult.isSuccess) {
          return Result.failure(masteryResult.error);
        }
        // Compensation incomplete: do not invite a blind retry, which
        // would store a second attempt and advance SM-2 again.
        _logger.w(
          'Attempt for question $questionId persisted but mastery write failed and compensation was incomplete (deleted: $deleted, question restored: ${restoredResult.isSuccess}); treating attempt as unit of success',
          masteryResult.error,
        );
        return Result.success(null);
      }

      return Result.success(null);
    } catch (e) {
      _logger.w('MasteryRecorder.recordAttempt failed', e);
      if (attempt != null && await _deleteAttempt(attempt.id)) {
        return Result.failure(e.toString());
      }
      if (attempt != null) {
        _logger.w(
          'Attempt persisted but a later step threw and compensation delete failed; treating attempt as unit of success',
          e,
        );
        return Result.success(null);
      }
      return Result.failure(e.toString());
    }
  }

  Future<bool> _deleteAttempt(String attemptId) async {
    try {
      final result = await _attemptRepo.delete(attemptId);
      if (result.isFailure) {
        _logger.w(
          'Failed to delete attempt $attemptId during compensation',
          result.error,
        );
      }
      return result.isSuccess;
    } catch (e) {
      _logger.w('Failed to delete attempt $attemptId during compensation', e);
      return false;
    }
  }

  QuestionSRData _deserializeSrData(String? json) {
    if (json == null || json.isEmpty) return const QuestionSRData();
    try {
      return QuestionSRData.fromJson(jsonDecode(json) as Map<String, dynamic>);
    } catch (e) {
      _logger.w('Failed to deserialize SR data', e);
      return const QuestionSRData();
    }
  }

  String _serializeSrData(QuestionSRData data) =>
      jsonEncode(data.toJson());
}
