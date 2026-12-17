import 'dart:convert';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/services/variant_mastery_rules.dart';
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

/// Failure cause attached to a [MasteryRecorder] [Result] when the
/// authoritative mastery write was persisted but a follow-up write failed.
///
/// Such a write is *not* safely retryable: the mastery graph (which owns the
/// SM-2 next review) has already advanced, so recording the same answer
/// again would count it twice. Callers must surface the error without
/// offering a retry; [MasteryRecordOutcomeX.masteryOutcome] classifies the
/// result for them.
class MasteryPartialFailure {
  const MasteryPartialFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Truthful outcome of a [MasteryRecorder] write.
enum MasteryRecordOutcome {
  /// Every write persisted; the answer was recorded exactly once.
  recorded,

  /// Nothing was persisted; retrying the same answer is safe.
  retryableFailure,

  /// The mastery write committed but a follow-up write failed. Retrying
  /// would advance mastery/SM-2 a second time, so callers must not retry.
  partialNonRetryable,
}

extension MasteryRecordOutcomeX on Result<void> {
  /// Classifies this result so a partial write is never mistaken for a clean
  /// failure that can be retried.
  MasteryRecordOutcome get masteryOutcome {
    if (isSuccess) return MasteryRecordOutcome.recorded;
    return cause is MasteryPartialFailure
        ? MasteryRecordOutcome.partialNonRetryable
        : MasteryRecordOutcome.retryableFailure;
  }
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
      return Result.failure(recordResult.error, cause: recordResult.cause);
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

    // Phase 1: read + pure SM-2 computation. Nothing is persisted here, so
    // any failure is retry-safe.
    final Question question;
    final SM2Result srResult;
    try {
      final questionResult = await _questionRepo.get(questionId);
      if (questionResult.isFailure) {
        return Result.failure(
          questionResult.error ?? 'Question_not_found: $questionId',
        );
      }
      final loaded = questionResult.data;
      if (loaded == null) {
        return Result.failure('Question_not_found: $questionId');
      }
      question = loaded;
      final grade = _srEngine.mapConfidenceToGrade(
        isCorrect: isCorrect,
        confidence: confidence,
      );
      srResult = _srEngine.scheduleReview(
        questionId: questionId,
        grade: grade,
        currentData: _deserializeSrData(question.srDataJson),
        now: now,
      );
    } catch (e, stackTrace) {
      _logger.w(
        'Failed to prepare attempt for question $questionId',
        e,
        stackTrace,
      );
      return Result.failure(e.toString());
    }

    // Phase 2: the authoritative mastery write is the commit point of this
    // unit of work. It owns SM-2 (the question mastery state stores the next
    // review) and applies the topic/question updates exactly once for this
    // answer. Nothing has been persisted before it, so a failure or throw
    // here leaves nothing to restore and the caller may safely retry.
    try {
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
        return Result.failure(masteryResult.error);
      }
    } catch (e, stackTrace) {
      _logger.w(
        'Mastery write threw for question $questionId; nothing persisted, retry is safe',
        e,
        stackTrace,
      );
      return Result.failure(e.toString());
    }

    // Phase 3: follow-up writes after the commit point. A failure here is a
    // partial write - mastery (and the SM-2 next review it owns) already
    // advanced - so it is reported as non-retryable instead of success.
    try {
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
        return _partialFailure(
          'Attempt write failed after mastery commit for question $questionId',
          attemptResult.error,
        );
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
        return _partialFailure(
          'SM-2 payload save failed after mastery commit for question $questionId',
          questionSaveResult.error,
        );
      }
    } catch (e, stackTrace) {
      _logger.w(
        'Follow-up write threw after mastery commit for question $questionId',
        e,
        stackTrace,
      );
      return Result.failure(
        'Follow-up write threw after mastery commit for question $questionId: $e',
        cause: MasteryPartialFailure(e.toString()),
      );
    }

    // Variant-family aggregation: a family is one concept, so once enough
    // distinct variants are demonstrated the concept-level verdict must
    // reach the base question too (#2100).
    await _aggregateVariantFamilyMastery(
      studentId: studentId,
      question: question,
    );

    return Result.success(null);
  }

  /// Reports a write that committed mastery but failed a follow-up step.
  ///
  /// Never returns success: the [MasteryPartialFailure] cause tells callers
  /// that a retry would advance mastery/SM-2 a second time.
  Result<void> _partialFailure(String message, String? detail) {
    final error = detail == null ? message : '$message: $detail';
    _logger.w(error);
    return Result.failure(error, cause: MasteryPartialFailure(error));
  }

  /// Re-aggregates a variant family's per-variant mastery through
  /// [VariantMasteryRules] and writes the concept-level verdict onto the
  /// family's base question.
  ///
  /// A variant family is one concept: a student who proves it across several
  /// surface forms must not leave the base question (and its topic
  /// statistics) at zero mastery, or readiness/weak-area targeting keeps
  /// selecting it as weak. Variants are generated from the base question, so
  /// the base is the family member with the earliest [Question.createdAt]
  /// (id as deterministic tie-break).
  ///
  /// Only a mastered concept is written back: a partially attempted family
  /// stays unmastered and the base is left untouched. Best-effort by design —
  /// the attempt itself is already persisted, so a failed aggregation is
  /// logged and never fails [recordAttempt].
  Future<void> _aggregateVariantFamilyMastery({
    required String studentId,
    required Question question,
  }) async {
    final groupId = question.variantGroupId;
    if (groupId.isEmpty) return;
    try {
      final familyResult =
          await _questionRepo.getByVariantGroupId(groupId);
      if (familyResult.isFailure || familyResult.data == null) {
        _logger.w(
          'Failed to load variant family $groupId for concept-mastery aggregation',
          familyResult.error,
        );
        return;
      }
      final family = familyResult.data!;
      if (family.length < 2) return;
      final familyIds = family.map((q) => q.id).toSet();

      final masteryRepo = _masteryGraphService.questionMasteryRepo;
      final allMasteryResult = await masteryRepo.getAllForStudent(studentId);
      if (allMasteryResult.isFailure || allMasteryResult.data == null) {
        _logger.w(
          'Failed to load question mastery for concept-mastery aggregation',
          allMasteryResult.error,
        );
        return;
      }
      final familyMasteries = allMasteryResult.data!
          .where((m) => familyIds.contains(m.questionId))
          .toList();
      if (!VariantMasteryRules.isConceptMastered(familyMasteries)) {
        // Not enough distinct variants demonstrated yet.
        return;
      }
      final conceptLevel =
          VariantMasteryRules.conceptMasteryLevel(familyMasteries);

      final sortedFamily = [...family]..sort((a, b) {
          final byCreatedAt = a.createdAt.compareTo(b.createdAt);
          return byCreatedAt != 0 ? byCreatedAt : a.id.compareTo(b.id);
        });
      final baseId = sortedFamily.first.id;
      final baseMasteryResult =
          await masteryRepo.getQuestionMasteryState(studentId, baseId);
      if (baseMasteryResult.isFailure || baseMasteryResult.data == null) {
        _logger.w(
          'Failed to load base question mastery $baseId for variant family $groupId',
          baseMasteryResult.error,
        );
        return;
      }
      final baseMastery = baseMasteryResult.data!;
      final aggregated = baseMastery.copyWith(
        // Never demote: keep the base's own mastery when it already exceeds
        // the family aggregate.
        masteryLevel: conceptLevel > baseMastery.masteryLevel
            ? conceptLevel
            : baseMastery.masteryLevel,
        // The concept is proven across variants, so it is no longer urgent.
        reviewUrgency: 0.0,
      );
      final saveResult =
          await masteryRepo.updateQuestionMasteryState(aggregated);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to persist concept mastery for base question $baseId',
          saveResult.error,
        );
      }
    } catch (e) {
      _logger.w(
        'Variant concept-mastery aggregation failed for ${question.id}',
        e,
      );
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
