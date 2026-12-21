import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider;
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/practice/data/repositories/session_draft_repository.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmAnswerEvaluatorProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/providers/app_providers.dart' show planOrchestratorProvider;

export 'package:studyking/core/providers/llm_providers.dart' show llmAnswerEvaluatorProvider;

/// Injectable clock for practice timing (question start / timeSpentMs),
/// so widget tests can advance time deterministically instead of relying
/// on wall-clock `DateTime.now()`.
final practiceClockProvider = Provider<Clock>((ref) => SystemClock());

final attemptRepositoryProvider = Provider<AttemptRepository>((ref) {
  return AttemptRepository();
});

final masteryStateRepositoryProvider = Provider<MasteryStateRepository>((ref) {
  return MasteryStateRepository();
});

final questionMasteryStateRepositoryProvider = Provider<QuestionMasteryStateRepository>((ref) {
  return QuestionMasteryStateRepository();
});

final topicDependencyRepositoryProvider = Provider<TopicDependencyRepository>((ref) {
  return TopicDependencyRepository();
});

final questionEvaluationRepositoryProvider = Provider<QuestionEvaluationRepository>((ref) {
  return QuestionEvaluationRepository();
});

final spacedRepetitionServiceProvider = Provider<SpacedRepetitionService>((ref) {
  final questionRepo = ref.watch(questionRepositoryProvider);
  final attemptRepo = ref.watch(attemptRepositoryProvider);
  final srEngine = ref.watch(spacedRepetitionEngineProvider);
  return SpacedRepetitionService(
    questionRepo: questionRepo,
    attemptRepo: attemptRepo,
    srEngine: srEngine,
    dailyReviewLimit: () => ref.read(settingsProvider).srDailyReviewLimit,
    minIntervalDays: () => ref.read(settingsProvider).srMinIntervalDays,
    maxIntervalDays: () => ref.read(settingsProvider).srMaxIntervalDays,
    minEaseFactor: () => ref.read(settingsProvider).srMinEaseFactor,
  );
});

final spacedRepetitionEngineProvider = Provider<SpacedRepetitionEngine>((ref) {
  return SpacedRepetitionEngine();
});

final masteryGraphServiceProvider = Provider<MasteryGraphService>((ref) {
  return MasteryGraphService(
    masteryStateRepo: ref.watch(masteryStateRepositoryProvider),
    questionMasteryRepo: ref.watch(questionMasteryStateRepositoryProvider),
    topicDependencyRepo: ref.watch(topicDependencyRepositoryProvider),
    questionEvaluationRepo: ref.watch(questionEvaluationRepositoryProvider),
  );
});

final masteryRecorderProvider = Provider<MasteryRecorder>((ref) {
  return MasteryRecorder(
    masteryGraphService: ref.watch(masteryGraphServiceProvider),
    srEngine: ref.watch(spacedRepetitionEngineProvider),
    attemptRepo: ref.watch(attemptRepositoryProvider),
    questionRepo: ref.watch(questionRepositoryProvider),
    evaluator: ref.watch(llmAnswerEvaluatorProvider),
    minIntervalDays: () => ref.read(settingsProvider).srMinIntervalDays,
    maxIntervalDays: () => ref.read(settingsProvider).srMaxIntervalDays,
    minEaseFactor: () => ref.read(settingsProvider).srMinEaseFactor,
  );
});

final readinessScorerProvider = Provider<ReadinessScorer>((ref) {
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final studentIdService = ref.watch(studentIdServiceProvider);
  return ReadinessScorer(
    masteryService: masteryService,
    studentIdService: studentIdService,
    attemptRepo: ref.watch(attemptRepositoryProvider),
  );
});

final examSessionServiceProvider = Provider<ExamSessionService>((ref) {
  return ExamSessionService(
    sessionRepo: ref.watch(sessionRepositoryProvider),
    studentIdService: ref.watch(studentIdServiceProvider),
    evaluator: ref.watch(llmAnswerEvaluatorProvider),
    planOrchestrator: ref.watch(planOrchestratorProvider),
  );
});

/// In-progress session drafts shared by the practice and exam screens.
final sessionDraftRepositoryProvider = Provider<SessionDraftRepository>((ref) {
  return SessionDraftRepository();
});

final mistakeReviewServiceProvider = Provider<MistakeReviewService>((ref) {
  return MistakeReviewService(
    attemptRepo: ref.watch(attemptRepositoryProvider),
    questionRepo: ref.watch(questionRepositoryProvider),
  );
});



