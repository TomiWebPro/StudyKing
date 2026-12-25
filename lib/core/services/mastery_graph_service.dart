import '../errors/result.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'mastery_calculation_service.dart';

/// Orchestrates mastery recording (recordAttempt, recordTopicAttempt,
/// recordQuestionAttempt). Remaining public methods are pass-through
/// delegations to the injected repositories — prefer calling the
/// repositories directly when adding new functionality.
class MasteryGraphService {
  static final Logger _logger = const Logger('MasteryGraphService');
  final MasteryStateRepository masteryStateRepo;
  final QuestionMasteryStateRepository questionMasteryRepo;
  final TopicDependencyRepository topicDependencyRepo;
  final QuestionEvaluationRepository questionEvaluationRepo;
  final MasteryCalculationService _calculationService;

  MasteryGraphService({
    MasteryStateRepository? masteryStateRepo,
    QuestionMasteryStateRepository? questionMasteryRepo,
    TopicDependencyRepository? topicDependencyRepo,
    QuestionEvaluationRepository? questionEvaluationRepo,
    MasteryCalculationService? calculationService,
  })  : masteryStateRepo = masteryStateRepo ?? MasteryStateRepository(),
        questionMasteryRepo = questionMasteryRepo ?? QuestionMasteryStateRepository(),
        topicDependencyRepo = topicDependencyRepo ?? TopicDependencyRepository(),
        questionEvaluationRepo = questionEvaluationRepo ?? QuestionEvaluationRepository(),
        _calculationService = calculationService ?? MasteryCalculationService();

  /// Opens every repository box. Each repository reports an open failure by
  /// returning `Result.failure`, so the first failure is propagated instead of
  /// being discarded inside a capture that only sees thrown exceptions.
  Future<Result<void>> init() async {
    final masteryStateInit = await masteryStateRepo.init();
    if (masteryStateInit.isFailure) {
      _logger.w('MasteryStateRepository init failed', masteryStateInit.error);
      return masteryStateInit;
    }

    final questionMasteryInit = await questionMasteryRepo.init();
    if (questionMasteryInit.isFailure) {
      _logger.w(
          'QuestionMasteryStateRepository init failed', questionMasteryInit.error);
      return questionMasteryInit;
    }

    final topicDependencyInit = await topicDependencyRepo.init();
    if (topicDependencyInit.isFailure) {
      _logger.w(
          'TopicDependencyRepository init failed', topicDependencyInit.error);
      return topicDependencyInit;
    }

    final evaluationInit = await questionEvaluationRepo.init();
    if (evaluationInit.isFailure) {
      _logger.w(
          'QuestionEvaluationRepository init failed', evaluationInit.error);
    }
    return evaluationInit;
  }

  Future<Result<void>> recordTopicAttempt({
    required String studentId,
    required String topicId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
  }) async {
    final topicMasteryResult =
        await masteryStateRepo.getMasteryState(studentId, topicId,
            subjectId: subjectId);
    if (topicMasteryResult.isFailure) {
      return Result.failure(topicMasteryResult.error);
    }

    final updatedTopicMastery = _calculationService.recordAttempt(
      current: topicMasteryResult.data!,
      isCorrect: isCorrect,
      confidence: confidence,
      timeSpentMs: timeSpentMs,
      subtopicId: subtopicId,
    );

    return masteryStateRepo.updateMasteryState(updatedTopicMastery);
  }

  Future<Result<void>> recordQuestionAttempt({
    required String studentId,
    required String questionId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    DateTime? sm2NextReview,
    DateTime? now,
  }) async {
    final questionMasteryResult =
        await questionMasteryRepo.getQuestionMasteryState(
            studentId, questionId);
    if (questionMasteryResult.isFailure) {
      return Result.failure(questionMasteryResult.error);
    }

    final questionMastery = questionMasteryResult.data!;
    final updated = questionMastery.recordAttempt(
      isCorrect: isCorrect,
      confidence: confidence,
      timeSpentMs: timeSpentMs,
      now: now ?? DateTime.now(),
      sm2NextReview: sm2NextReview,
    );

    return questionMasteryRepo.updateQuestionMasteryState(updated);
  }

  /// Thin wrapper that calls [recordTopicAttempt] and [recordQuestionAttempt]
  /// sequentially. This is the single authoritative write for one answer:
  /// question mastery counters/streak/history are incremented exactly once
  /// (here, with the caller's SM-2 [sm2NextReview]), and the topic snapshot
  /// taken before the topic write is restored if the question write fails,
  /// so a failed call leaves no partially-applied topic update behind.
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String topicId,
    required String questionId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
    DateTime? sm2NextReview,
    DateTime? now,
  }) async {
    final topicSnapshotResult = await masteryStateRepo.getMasteryState(
      studentId,
      topicId,
      subjectId: subjectId,
    );
    if (topicSnapshotResult.isFailure) {
      return Result.failure(topicSnapshotResult.error);
    }
    final topicSnapshot = topicSnapshotResult.data!;

    final topicResult = await recordTopicAttempt(
      studentId: studentId,
      topicId: topicId,
      isCorrect: isCorrect,
      confidence: confidence,
      timeSpentMs: timeSpentMs,
      subtopicId: subtopicId,
      subjectId: subjectId,
    );
    if (topicResult.isFailure) return topicResult;

    Result<void> questionResult;
    try {
      questionResult = await recordQuestionAttempt(
        studentId: studentId,
        questionId: questionId,
        isCorrect: isCorrect,
        confidence: confidence,
        timeSpentMs: timeSpentMs,
        sm2NextReview: sm2NextReview,
        now: now,
      );
    } catch (e, stackTrace) {
      // A throw must be handled like a failure: otherwise the topic update
      // above stays applied and a retry would advance it a second time.
      _logger.w(
        'Question mastery write threw for question $questionId',
        e,
        stackTrace,
      );
      questionResult = Result.failure(e.toString());
    }
    if (questionResult.isFailure) {
      try {
        final restoreResult =
            await masteryStateRepo.updateMasteryState(topicSnapshot);
        if (restoreResult.isFailure) {
          _logger.w(
            'Failed to restore topic mastery after question mastery failure for topic $topicId',
            restoreResult.error,
          );
        }
      } catch (e, stackTrace) {
        _logger.w(
          'Failed to restore topic mastery after question mastery failure for topic $topicId',
          e,
          stackTrace,
        );
      }
    }
    return questionResult;
  }

  // proxy: delegates to masteryStateRepo.getMasteryState
  Future<Result<MasteryState>> getTopicMastery(
      String studentId, String topicId) {
    return masteryStateRepo.getMasteryState(studentId, topicId);
  }

  // proxy: delegates to questionMasteryRepo.getQuestionMasteryState
  Future<Result<QuestionMasteryState>> getQuestionMastery(
      String studentId, String questionId) {
    return questionMasteryRepo.getQuestionMasteryState(studentId, questionId);
  }

  // proxy: delegates to questionMasteryRepo.getAllForStudent
  Future<Result<List<QuestionMasteryState>>> getAllQuestionMastery(
      String studentId) {
    return questionMasteryRepo.getAllForStudent(studentId);
  }

  // proxy: delegates to questionMasteryRepo.getDueQuestions
  Future<Result<List<QuestionMasteryState>>> getQuestionsDueForReview(
    String studentId, {
    DateTime? asOf,
  }) {
    return questionMasteryRepo.getDueQuestions(studentId, asOf: asOf);
  }

  // proxy: delegates to questionMasteryRepo.getAtRiskQuestions
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) {
    return questionMasteryRepo.getAtRiskQuestions(
        studentId, threshold: threshold);
  }

  // proxy: delegates to masteryStateRepo.getTopicsNeedingReview
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) {
    return masteryStateRepo.getTopicsNeedingReview(studentId);
  }

  // proxy: delegates to masteryStateRepo.getWeakTopics
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) {
    return masteryStateRepo.getWeakTopics(studentId, subjectId: subjectId);
  }

  // proxy: delegates to masteryStateRepo.getMasterySnapshot
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) {
    return masteryStateRepo.getMasterySnapshot(studentId);
  }

  // proxy: delegates to questionEvaluationRepo.migrateFromLegacy
  Future<Result<void>> migrateLegacyQuestion({
    required String questionId,
    String? markscheme,
    String? correctAnswer,
    String? explanation,
  }) {
    return questionEvaluationRepo.migrateFromLegacy(
      questionId: questionId,
      markscheme: markscheme,
      correctAnswer: correctAnswer,
      explanation: explanation,
    );
  }

  // proxy: delegates to questionEvaluationRepo.saveEvaluation
  Future<Result<void>> saveEvaluation(QuestionEvaluation evaluation) {
    return questionEvaluationRepo.saveEvaluation(evaluation);
  }

  // proxy: delegates to masteryStateRepo.getAllMasteryStates
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) {
    return masteryStateRepo.getAllMasteryStates(studentId);
  }

  // proxy: delegates to masteryStateRepo.getMasteryState
  Future<Result<double>> getReadinessScore(
      String studentId, String topicId) async {
    final result =
        await masteryStateRepo.getMasteryState(studentId, topicId);
    if (result.isFailure) return Result.failure(result.error);
    return Result.success(result.data!.readinessScore);
  }

  // proxy: delegates to masteryStateRepo.getMasteryState
  Future<Result<double>> getReviewUrgency(
      String studentId, String topicId) async {
    final result =
        await masteryStateRepo.getMasteryState(studentId, topicId);
    if (result.isFailure) return Result.failure(result.error);
    return Result.success(result.data!.reviewUrgency);
  }
}
