import 'dart:convert';
import 'package:uuid/uuid.dart';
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
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/services/student_id_service.dart';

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
  final StudentIdService? _studentIdService;

  MasteryRecorder({
    required MasteryGraphService masteryGraphService,
    required SpacedRepetitionEngine srEngine,
    required AttemptRepository attemptRepo,
    required QuestionRepository questionRepo,
    LlmAnswerEvaluator? evaluator,
    StudentIdService? studentIdService,
  })  : _masteryGraphService = masteryGraphService,
        _srEngine = srEngine,
        _attemptRepo = attemptRepo,
        _questionRepo = questionRepo,
        _evaluator = evaluator,
        _studentIdService = studentIdService;

  /// Records one graded answer: attempt row, SM-2 data and mastery graph.
  ///
  /// [attemptId] is an optional idempotency key. When supplied and an
  /// attempt with that id already exists for the question, the call is a
  /// no-op success: the answer was already recorded, so SM-2 and mastery
  /// must not advance a second time (#3927). Callers that can retry the
  /// same logical answer after a process death (exam resume) pass a
  /// deterministic id; everything else keeps the random uuid.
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
    String? attemptId,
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
      attemptId: attemptId,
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
    String? attemptId,
  }) async {
    // Idempotency check before anything is written: a retry of the same
    // logical answer (same attempt id) must not create a second attempt or
    // advance SM-2/mastery twice (#3927). A read failure is propagated
    // rather than treated as "no duplicate": guessing here would either
    // double-count or silently drop a mastery event.
    if (attemptId != null) {
      final existingAttempts = await _attemptRepo.getByQuestion(questionId);
      if (existingAttempts.isFailure) {
        _logger.w(
          'Failed to check for an existing attempt $attemptId on question $questionId',
          existingAttempts.error,
        );
        return Result.failure(
          existingAttempts.error,
          errorKind: existingAttempts.errorKind,
        );
      }
      if (existingAttempts.data!.any((attempt) => attempt.id == attemptId)) {
        _logger.w(
          'Attempt $attemptId already recorded for question $questionId; skipping duplicate SM-2/mastery write',
        );
        return Result.success(null);
      }
    }
    final now = timestamp ?? DateTime.now();
    StudentAttempt? attempt;

    try {
      // A storage failure must never masquerade as a missing question: the
      // repository error is propagated, and Question_not_found is only
      // produced by a read that succeeded without a value.
      final questionResult = (await _questionRepo.get(questionId)).resolveRead(
        onMissing: () => 'Question_not_found: $questionId',
        logger: _logger,
        context: 'Failed to read question $questionId',
      );
      if (questionResult.isFailure) {
        return Result.failure(
          questionResult.error,
          errorKind: questionResult.errorKind,
        );
      }
      final question = questionResult.data!;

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

      // A timestamp-derived id collides when two attempts for the same
      // question land in the same millisecond and the repository `put`
      // overwrites the first one. A v4 uuid is unique per attempt. Callers
      // that retry the same logical answer pass a deterministic id instead
      // so the check above can recognise the replay (#3927).
      attempt = StudentAttempt(
        id: attemptId ?? const Uuid().v4(),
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

      // Answering a question is studying: refresh lastActivityAt
      // so absence gates measure real activity in a long-running
      // session instead of the app launch instant.
      await (_studentIdService ?? StudentIdService.shared)
          .updateLastActivity();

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

      // Variant-family aggregation: a family is one concept, so once enough
      // distinct variants are demonstrated the concept-level verdict must
      // reach the base question too (#2100).
      await _aggregateVariantFamilyMastery(
        studentId: studentId,
        question: question,
        now: now,
      );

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
  /// The base's own history is never overwritten by family evidence: the
  /// written level is the higher of the base's direct mastery and the family's
  /// *current* concept level, and review urgency is only cleared while the
  /// family is actually mastered. Everything is recomputed from current
  /// evidence on every call, so the aggregate cannot ratchet: a family that
  /// later loses mastery evidence releases the base again instead of leaving a
  /// historical maximum behind (#3315). A family that never reached mastery
  /// and has no base record yet leaves the base untouched. Best-effort by
  /// design — the attempt itself is already persisted, so a failed aggregation
  /// is logged and never fails [recordAttempt].
  Future<void> _aggregateVariantFamilyMastery({
    required String studentId,
    required Question question,
    required DateTime now,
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

      final sortedFamily = [...family]..sort((a, b) {
          final byCreatedAt = a.createdAt.compareTo(b.createdAt);
          return byCreatedAt != 0 ? byCreatedAt : a.id.compareTo(b.id);
        });
      final baseId = sortedFamily.first.id;

      // Read the base from the already-loaded snapshot instead of
      // getQuestionMasteryState, which creates a record on first read: a
      // family that never reached mastery must not materialize base state.
      QuestionMasteryState? baseMastery;
      for (final mastery in familyMasteries) {
        if (mastery.questionId == baseId) {
          baseMastery = mastery;
          break;
        }
      }
      final familyMastered =
          VariantMasteryRules.isConceptMastered(familyMasteries);
      if (baseMastery == null) {
        if (!familyMastered) return;
        final baseMasteryResult =
            await masteryRepo.getQuestionMasteryState(studentId, baseId);
        if (baseMasteryResult.isFailure || baseMasteryResult.data == null) {
          _logger.w(
            'Failed to load base question mastery $baseId for variant family $groupId',
            baseMasteryResult.error,
          );
          return;
        }
        baseMastery = baseMasteryResult.data!;
      }

      // Separate the base's own history from family evidence (#3315). The
      // stored level/urgency may be a previous aggregate, so recompute what
      // the base's own counters, streak and recency justify and treat that as
      // the direct component.
      final directLevel = baseMastery.directMasteryLevel(now: now);
      final directUrgency = baseMastery.directReviewUrgency(now: now);

      // Feed the family a normalized base copy so the concept level reflects
      // current variant evidence instead of a stale aggregate written by an
      // earlier promotion.
      final normalizedFamily = [
        for (final mastery in familyMasteries)
          mastery.questionId == baseId
              ? mastery.copyWith(masteryLevel: directLevel)
              : mastery,
      ];
      final conceptLevel = familyMastered
          ? VariantMasteryRules.conceptMasteryLevel(normalizedFamily)
          : 0.0;

      final familyExceedsDirect = familyMastered && conceptLevel > directLevel;
      final aggregated = baseMastery.copyWith(
        // Family evidence may raise the base but never erase direct success.
        masteryLevel: familyExceedsDirect ? conceptLevel : directLevel,
        // Only currently-proven family mastery deprioritizes review; a stale
        // promotion must not keep suppressing it.
        reviewUrgency:
            familyMastered && conceptLevel >= directLevel ? 0.0 : directUrgency,
      );
      if (aggregated.masteryLevel == baseMastery.masteryLevel &&
          aggregated.reviewUrgency == baseMastery.reviewUrgency) {
        // No evidence change: skip the write.
        return;
      }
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
