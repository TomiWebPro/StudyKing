import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/app_providers.dart'
    show databaseProvider, planOrchestratorProvider;
import '../../../core/providers/llm_providers.dart' show llmServiceProvider, llmTaskManagerProvider, modelRouterProvider;
import '../../../core/services/llm/model_router.dart' show LlmTaskType;
import '../../../features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import '../../../features/teaching/data/repositories/tutor_session_repository.dart';
import '../../lessons/data/repositories/lesson_repository.dart';
import '../services/session_query_service.dart';
import '../services/lesson_agent_service.dart';
import '../services/lesson_study_recorder.dart';
import '../services/slide_deck_generator.dart';

final lessonRepositoryProvider = Provider<LessonRepository>((ref) {
  return ref.watch(databaseProvider).lessonRepository;
});

final tutorSessionRepositoryProvider = Provider<TutorSessionRepository>((ref) {
  return ref.watch(databaseProvider).tutorSessionRepository;
});

final lessonServiceProvider = Provider<SessionQueryService>((ref) {
  return SessionQueryService(database: ref.watch(databaseProvider));
});

/// Records lesson study through the same canonical paths tutor sessions use
/// (session row, mastery, plan activity), so lesson minutes/answers are never
/// discarded by the detail screen (#2475).
final lessonStudyRecorderProvider = Provider<LessonStudyRecorder>((ref) {
  return LessonStudyRecorder(
    sessionRepository: ref.watch(databaseProvider).sessionRepository,
    masteryService: ref.watch(masteryGraphServiceProvider),
    planOrchestrator: ref.watch(planOrchestratorProvider),
  );
});

/// Slide-deck generator wired into the ingestion pipeline (#2741).
/// Slide-deck LLM calls use the `slide_deck_*` features, which
/// [LlmTaskType.fromFeature] maps to the generation task, so the model
/// resolves through the model router's per-task generation config
/// (falling back to the selected model) instead of a hardcoded id.
final slideDeckGeneratorProvider = Provider<SlideDeckGenerator>((ref) {
  return SlideDeckGenerator(
    llmService: ref.watch(llmServiceProvider),
    modelId: ref.watch(modelRouterProvider).resolve(LlmTaskType.generation),
    lessonRepository: ref.watch(lessonRepositoryProvider),
  );
});

final lessonAgentServiceProvider = Provider<LessonAgentService>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  return LessonAgentService(
    llmService: llmService,
    // #2360: resolve the model from the live router (which follows
    // selectedModelProvider and per-task overrides) instead of the persisted
    // settings box, so a runtime provider/model switch never sends the old
    // provider's model id to the new endpoint.
    modelId: ref.watch(modelRouterProvider).resolve(LlmTaskType.generation),
    lessonRepository: ref.watch(lessonRepositoryProvider),
    database: ref.watch(databaseProvider),
    taskManager: ref.watch(llmTaskManagerProvider),
  );
});
