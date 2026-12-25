import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show llmAnswerEvaluatorProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart';
import 'package:studyking/core/utils/clock.dart';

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
  // One source of truth for SR settings (#2773): the settings record,
  // exposed through settingsProvider (never the Hive box directly). Only the
  // value actually used is selected: watching the whole record rebuilt the
  // service on every unrelated settings notification.
  final dailyReviewLimit = ref.watch(
    settingsProvider.select((settings) => settings.srDailyReviewLimit),
  );
  return SpacedRepetitionService(
    questionRepo: questionRepo,
    attemptRepo: attemptRepo,
    srEngine: srEngine,
    dailyReviewLimit: dailyReviewLimit,
  );
});

final spacedRepetitionEngineProvider = Provider<SpacedRepetitionEngine>((ref) {
  // Wire the Settings-screen SR values into the engine (#2773): before
  // this the engine always used its built-in 200-day/1.3 defaults and
  // the settings UI was dead. Selecting only the SR fields rebuilds the
  // engine when one of them changes, not on every settings notification.
  final sr = ref.watch(
    settingsProvider.select(
      (settings) => (
        settings.srMinIntervalDays,
        settings.srMaxIntervalDays,
        settings.srMinEaseFactor,
      ),
    ),
  );
  return SpacedRepetitionEngine(
    minInterval: Duration(days: sr.$1),
    maxInterval: Duration(days: sr.$2),
    minEaseFactor: sr.$3,
  );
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
  );
});

final readinessScorerProvider = Provider<ReadinessScorer>((ref) {
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final studentIdService = ref.watch(studentIdServiceProvider);
  return ReadinessScorer(
    masteryService: masteryService,
    studentIdService: studentIdService,
  );
});

final examSessionServiceProvider = Provider<ExamSessionService>((ref) {
  return ExamSessionService(
    sessionRepo: ref.watch(sessionRepositoryProvider),
    studentIdService: ref.watch(studentIdServiceProvider),
    evaluator: ref.watch(llmAnswerEvaluatorProvider),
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



