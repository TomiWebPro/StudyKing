import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider;
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';
import 'package:studyking/features/flashcards/services/flashcard_review_service.dart';
import 'package:studyking/features/flashcards/services/study_guide_generator.dart';
import 'package:studyking/features/flashcards/services/concept_map_generator.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show spacedRepetitionEngineProvider, masteryGraphServiceProvider, practiceClockProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart' show sessionRepositoryProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider;

final flashcardRepoProvider = Provider<FlashcardRepository>((ref) {
  return FlashcardRepository();
});

final studyGuideRepoProvider = Provider<StudyGuideRepository>((ref) {
  return StudyGuideRepository();
});

final conceptMapRepoProvider = Provider<ConceptMapRepository>((ref) {
  return ConceptMapRepository();
});

final flashcardGeneratorProvider = Provider<FlashcardGenerator>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final flashcardRepo = ref.watch(flashcardRepoProvider);
  return FlashcardGenerator(
    llmService: llmService,
    flashcardRepository: flashcardRepo,
  );
});

final flashcardReviewServiceProvider = Provider<FlashcardReviewService>((ref) {
  final flashcardRepo = ref.watch(flashcardRepoProvider);
  // One SM-2 engine for the whole app: flashcards must not run a parallel
  // scheduling stack beside practice.
  final srEngine = ref.watch(spacedRepetitionEngineProvider);
  return FlashcardReviewService(
    flashcardRepository: flashcardRepo,
    srEngine: srEngine,
    masteryService: ref.watch(masteryGraphServiceProvider),
    sessionRepository: ref.watch(sessionRepositoryProvider),
    studentIdService: ref.watch(studentIdServiceProvider),
    clock: ref.watch(practiceClockProvider),
  );
});

/// Number of flashcards due for spaced-repetition review right now.
///
/// The dashboard reads this to make the generated deck discoverable. A
/// repository failure degrades to `0` instead of surfacing an error card, so a
/// broken deck never blocks the rest of the dashboard.
final flashcardDueCountProvider = FutureProvider<int>((ref) async {
  final service = ref.watch(flashcardReviewServiceProvider);
  final result = await service.getDueCount();
  return result.data ?? 0;
});

final studyGuideGeneratorProvider = Provider<StudyGuideGenerator>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final repo = ref.watch(studyGuideRepoProvider);
  return StudyGuideGenerator(llmService: llmService, repository: repo);
});

final conceptMapGeneratorProvider = Provider<ConceptMapGenerator>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final repo = ref.watch(conceptMapRepoProvider);
  return ConceptMapGenerator(llmService: llmService, repository: repo);
});
