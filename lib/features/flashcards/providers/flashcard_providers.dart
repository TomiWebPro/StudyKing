import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider;
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';
import 'package:studyking/features/flashcards/services/flashcard_review_service.dart';
import 'package:studyking/features/flashcards/services/study_guide_generator.dart';
import 'package:studyking/features/flashcards/services/concept_map_generator.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;

/// Per-student review state, kept outside the shared card box (#1666).
final flashcardReviewStateRepoProvider =
    Provider<FlashcardReviewStateRepository>((ref) {
      return FlashcardReviewStateRepository();
    });

final flashcardRepoProvider = Provider<FlashcardRepository>((ref) {
  return FlashcardRepository(
    reviewStateRepository: ref.watch(flashcardReviewStateRepoProvider),
  );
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
  // Watching (not reading) the id rebuilds dependent providers such as
  // flashcardDueCountProvider once the id resolves on first launch; a review
  // is never filed under an empty student (#1666).
  final studentId = ref.watch(studentIdValueProvider);
  return FlashcardReviewService(
    flashcardRepository: ref.watch(flashcardRepoProvider),
    reviewStateRepository: ref.watch(flashcardReviewStateRepoProvider),
    studentId: studentId,
    dailyReviewLimit: () => ref.read(settingsProvider).srDailyReviewLimit,
    minIntervalDays: () => ref.read(settingsProvider).srMinIntervalDays,
    maxIntervalDays: () => ref.read(settingsProvider).srMaxIntervalDays,
    minEaseFactor: () => ref.read(settingsProvider).srMinEaseFactor,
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
