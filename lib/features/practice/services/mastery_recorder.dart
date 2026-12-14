import 'dart:convert';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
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
  final QuestionMasteryStateRepository _questionMasteryRepo;
  final QuestionRepository _questionRepo;
  final LlmAnswerEvaluator? _evaluator;

  MasteryRecorder({
    required MasteryGraphService masteryGraphService,
    required SpacedRepetitionEngine srEngine,
    required AttemptRepository attemptRepo,
    required QuestionMasteryStateRepository questionMasteryRepo,
    required QuestionRepository questionRepo,
    LlmAnswerEvaluator? evaluator,
  })  : _masteryGraphService = masteryGraphService,
        _srEngine = srEngine,
        _attemptRepo = attemptRepo,
        _questionMasteryRepo = questionMasteryRepo,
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

      final attempt = StudentAttempt(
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

      final masteryResult = await _masteryGraphService.recordAttempt(
        studentId: studentId,
        topicId: topicId,
        questionId: questionId,
        isCorrect: isCorrect,
        confidence: confidence,
        timeSpentMs: timeSpentMs,
        subjectId: subjectId,
      );
      if (masteryResult.isFailure) {
        _logger.w('MasteryGraphService.recordAttempt failed: ${masteryResult.error}');
      }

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
        return Result.failure(questionSaveResult.error);
      }

      final questionMasteryResult = await _questionMasteryRepo.getQuestionMasteryState(
        studentId,
        questionId,
      );
      if (questionMasteryResult.isSuccess && questionMasteryResult.data != null) {
        final updatedQM = questionMasteryResult.data!.recordAttempt(
          isCorrect: isCorrect,
          confidence: confidence,
          timeSpentMs: timeSpentMs,
          now: now,
          sm2NextReview: srResult.nextReview,
        );
        final qmUpdateResult =
            await _questionMasteryRepo.updateQuestionMasteryState(updatedQM);
        if (qmUpdateResult.isFailure) {
          _logger.w(
            'Failed to update question mastery state for question $questionId',
            qmUpdateResult.error,
          );
          return Result.failure(qmUpdateResult.error);
        }
      }

      return Result.success(null);
    } catch (e) {
      _logger.w('MasteryRecorder.recordAttempt failed', e);
      return Result.failure(e.toString());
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
