import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/spaced_repetition_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/logger.dart';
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
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider, modelRouterProvider;
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show whisperAsrEngineProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/utils/clock.dart';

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

final _srSettingsLogger = const Logger('SrSettings');

/// Reads one integer SR setting from the settings box the Settings
/// screen writes (#2773). Falls back to [defaultValue] when the box is
/// not open yet (startup/tests) or the stored value is not an int.
int _readSrSettingInt(String key, int defaultValue) {
  try {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return defaultValue;
    final value = Hive.box(HiveBoxNames.settings).get(key);
    return value is int ? value : defaultValue;
  } catch (e) {
    _srSettingsLogger.w('Failed to read SR setting "$key"', e);
    return defaultValue;
  }
}

/// Reads the SR min-ease setting; same fallback rules as
/// [_readSrSettingInt].
double _readSrMinEaseFactor() {
  try {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
      return SrConfig.defaultMinEaseFactor;
    }
    final value =
        Hive.box(HiveBoxNames.settings).get(SrConfig.keyMinEaseFactor);
    return value is num
        ? value.toDouble()
        : SrConfig.defaultMinEaseFactor;
  } catch (e) {
    _srSettingsLogger.w('Failed to read SR setting min ease factor', e);
    return SrConfig.defaultMinEaseFactor;
  }
}

final spacedRepetitionServiceProvider = Provider<SpacedRepetitionService>((ref) {
  final questionRepo = ref.watch(questionRepositoryProvider);
  final attemptRepo = ref.watch(attemptRepositoryProvider);
  final srEngine = ref.watch(spacedRepetitionEngineProvider);
  return SpacedRepetitionService(
    questionRepo: questionRepo,
    attemptRepo: attemptRepo,
    srEngine: srEngine,
    dailyReviewLimit: _readSrSettingInt(
      SrConfig.keyDailyReviewLimit,
      SrConfig.defaultDailyReviewLimit,
    ),
  );
});

final spacedRepetitionEngineProvider = Provider<SpacedRepetitionEngine>((ref) {
  // Wire the Settings-screen SR values into the engine (#2773): before
  // this the engine always used its built-in 200-day/1.3 defaults and
  // the settings UI was dead. Invalidated from the settings screen so
  // a change applies to the next scheduling decision.
  return SpacedRepetitionEngine(
    minInterval: Duration(
      days: _readSrSettingInt(
        SrConfig.keyMinIntervalDays,
        SrConfig.defaultMinIntervalDays,
      ),
    ),
    maxInterval: Duration(
      days: _readSrSettingInt(
        SrConfig.keyMaxIntervalDays,
        SrConfig.defaultMaxIntervalDays,
      ),
    ),
    minEaseFactor: _readSrMinEaseFactor(),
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

final llmAnswerEvaluatorProvider = Provider<LlmAnswerEvaluator>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  // Rich answers include drawings/graphs, so the grading client must reach a
  // model that can actually see the submission.
  final router = ref.watch(modelRouterProvider);
  final modelId = router.resolveMultimodal(
    preferredModelId: router.resolve(LlmTaskType.evaluation),
  );
  final asrEngine = ref.watch(whisperAsrEngineProvider);
  return LlmAnswerEvaluator(
    llmClient: LlmGradingMultimodalClient(
      llmService: llmService,
      modelId: modelId,
    ),
    transcriptionService: WhisperTranscriptionService(asrEngine: asrEngine),
    messages: ValidationMessagesForEvaluator.english,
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

final mistakeReviewServiceProvider = Provider<MistakeReviewService>((ref) {
  return MistakeReviewService(
    attemptRepo: ref.watch(attemptRepositoryProvider),
    questionRepo: ref.watch(questionRepositoryProvider),
  );
});


