import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/app_providers.dart' show databaseProvider, localeProvider, notificationServiceProvider, planOrchestratorProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider, spacedRepetitionServiceProvider, masteryRecorderProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart' show longTermMemoryProvider;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider, modelRouterProvider, llmTaskManagerProvider, llmUsageMeterProvider;
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart' show prepBudgetServiceProvider;
import 'package:studyking/features/planner/providers/planner_providers.dart'
    show plannerServiceProvider;
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/teaching/services/tutor_service.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/features/teaching/services/lesson_recap_service.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/mentor/services/tools/pre_generate_lesson_tool.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart' show lessonAgentServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart' show topicRepositoryProvider;

final teachingModelIdProvider = Provider<String>((ref) {
  return ref.watch(modelRouterProvider).resolve(LlmTaskType.tutor);
});

/// Model for the per-turn conversation-intent decision (#3471): cheap
/// structured classification, so it uses the classification model instead of
/// spending a full tutor-model call on every turn.
final intentModelIdProvider = Provider<String>((ref) {
  return ref.watch(modelRouterProvider).resolve(LlmTaskType.classification);
});

/// Model selected for exercise/answer evaluation (balanced capability).
final evaluationModelIdProvider = Provider<String>((ref) {
  return ref.watch(modelRouterProvider).resolve(LlmTaskType.evaluation);
});

/// Model selected for long-context summarization work.
final summarizationModelIdProvider = Provider<String>((ref) {
  return ref.watch(modelRouterProvider).resolve(LlmTaskType.summarization);
});

final clockProvider = Provider<Clock>((ref) => SystemClock());

final exerciseEvaluatorProvider = Provider<ExerciseEvaluator>((ref) {
  final locale = ref.watch(localeProvider);
  return ExerciseEvaluator(
    llmService: ref.watch(llmServiceProvider),
    modelId: ref.watch(evaluationModelIdProvider),
    localeName: locale.languageCode,
  );
});

/// Pre-generate lesson tool wired into TutorService so that post-lesson prep
/// produces real structured lesson blocks (slides, examples, exercises, recap)
/// instead of a one-line placeholder (Vision Next-Term §4.1, §4.3).
///
/// Returns null when the configured provider cannot be used (no API key for
/// a cloud provider) — the TutorService falls back to a minimal placeholder
/// in that case, matching the null-agent guard pattern used by
/// `llmAgentProvider`. Keyless local providers (Ollama) stay enabled
/// (#1348).
final preGenerateLessonToolProvider = Provider<PreGenerateLessonTool?>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  if (!llmService.config.canUseProvider) return null;
  return PreGenerateLessonTool(
    lessonAgentService: ref.watch(lessonAgentServiceProvider),
    taskManager: ref.watch(llmTaskManagerProvider),
    usageMeter: ref.watch(llmUsageMeterProvider),
    budgetService: ref.watch(prepBudgetServiceProvider),
    notificationService: ref.watch(notificationServiceProvider),
  );
});

final tutorServiceProvider = Provider<TutorService>((ref) {
  final database = ref.watch(databaseProvider);
  final service = TutorService(
    database: database,
    llmService: ref.watch(llmServiceProvider),
    masteryService: ref.watch(masteryGraphServiceProvider),
    spacedRepetitionService: ref.watch(spacedRepetitionServiceProvider),
    modelId: ref.watch(teachingModelIdProvider),
    intentModelId: ref.watch(intentModelIdProvider),
    exerciseEvaluator: ref.watch(exerciseEvaluatorProvider),
    conversationRepository: database.conversationRepository,
    lessonRepository: database.lessonRepository,
    voiceService: ref.watch(voiceServiceProvider),
    planOrchestrator: ref.watch(planOrchestratorProvider),
    plannerService: ref.watch(plannerServiceProvider),
    longTermMemory: ref.watch(longTermMemoryProvider),
    feedbackRepository: ref.watch(lessonFeedbackRepositoryProvider),
    clock: ref.watch(clockProvider),
    preGenerateLessonTool: ref.watch(preGenerateLessonToolProvider),
    masteryRecorder: ref.watch(masteryRecorderProvider),
    learningAnalytics: ref.watch(learningMethodAnalyticsServiceProvider),
    topicRepository: ref.watch(topicRepositoryProvider),
    localeName: ref.watch(localeProvider).languageCode,
    // Generation and reads share one recap service: the summarization model,
    // the student's locale and the injected clock instead of the tutor model,
    // a hard-coded 'en' and SystemClock (#2255).
    lessonRecapService: ref.watch(lessonRecapServiceProvider),
    // Read at use time so restored prep tasks (which run without a live
    // lesson) follow the current locale instead of a stale startLesson value
    // (#2098). From the container: a lesson keeps running on this service
    // while a changed dependency is about to replace it, and `ref` may not be
    // used in between.
    localeNameResolver: () => ref.container.read(localeProvider).languageCode,
    // Reads image answers (drawing canvas) so exercises answered with a
    // picture are evaluated and recorded like text answers (#2099).
    visionInterpretationService: ref.watch(visionInterpretationServiceProvider),
  );
  // Release the service's TaskReconstructor registration when the provider is
  // rebuilt (e.g. locale change) or the container is disposed, so a stale
  // TutorService never keeps reconstructing prep tasks (issue #2214).
  ref.onDispose(service.dispose);
  return service;
});

final lessonRecapRepositoryProvider = Provider<LessonRecapRepository>((ref) {
  return LessonRecapRepository();
});

final lessonRecapServiceProvider = Provider<LessonRecapService>((ref) {
  final repo = ref.watch(lessonRecapRepositoryProvider);
  return LessonRecapService(
    llmService: ref.watch(llmServiceProvider),
    modelId: ref.watch(summarizationModelIdProvider),
    repository: repo,
    localeName: ref.watch(localeProvider).languageCode,
    // Same clock as the rest of the teaching stack, so a clockProvider
    // override reaches recap timestamps too (#2255).
    clock: ref.watch(clockProvider),
  );
});
