import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/app_providers.dart' show databaseProvider, settingsProvider;
import '../../../core/providers/llm_providers.dart' show llmServiceProvider, llmTaskManagerProvider;
import '../../../features/teaching/data/repositories/tutor_session_repository.dart';
import '../../lessons/data/repositories/lesson_repository.dart';
import '../services/session_query_service.dart';
import '../services/lesson_agent_service.dart';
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

final lessonAgentServiceProvider = Provider<LessonAgentService>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  return LessonAgentService(
    llmService: llmService,
    modelId: ref.watch(settingsProvider).selectedModel,
    lessonRepository: ref.watch(lessonRepositoryProvider),
    database: ref.watch(databaseProvider),
    taskManager: ref.watch(llmTaskManagerProvider),
  );
});

/// #1095: production construction of the slide-deck generator. Without
/// this provider (and its wiring into `contentPipelineProvider`) the
/// slide-deck stage in ContentPipeline could never run: its generator
/// was only ever constructed inside its own file and unit test.
final slideDeckGeneratorProvider = Provider<SlideDeckGenerator>((ref) {
  return SlideDeckGenerator(
    llmService: ref.watch(llmServiceProvider),
    modelId: ref.watch(settingsProvider).selectedModel,
    lessonRepository: ref.watch(lessonRepositoryProvider),
  );
});
