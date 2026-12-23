import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Hand-written in-memory per-student state store used to prove the service
/// writes reviews through the injected dependency.
class _RecordingFakeReviewStateRepository
    extends FlashcardReviewStateRepository {
  final Map<String, FlashcardReviewState> storage = {};

  @override
  Future<Result<FlashcardReviewState?>> getState(
    String studentId,
    String cardId,
  ) async => Result.success(
    storage[FlashcardReviewState.keyFor(studentId, cardId)],
  );

  @override
  Future<Result<void>> saveState(FlashcardReviewState state) async {
    storage[state.storageKey] = state;
    return Result.success(null);
  }

  @override
  Future<Result<Map<String, FlashcardReviewState>>> getAllForStudent(
    String studentId,
  ) async => Result.success({
    for (final state in storage.values)
      if (state.studentId == studentId) state.cardId: state,
  });
}

/// A hand-written recording fake for [FlashcardRepository].
/// Beyond the construction-only behavior of the old fake, it tracks which
/// repository methods were actually invoked so tests can assert that the
/// downstream service truly uses the injected dependency.
class _RecordingFakeFlashcardRepository extends FlashcardRepository {
  _RecordingFakeFlashcardRepository(this.states)
    : super(reviewStateRepository: states);

  final _RecordingFakeReviewStateRepository states;
  final Map<String, Flashcard> _storage = {};

  int getAllCalls = 0;
  int getCalls = 0;
  int createCalls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Flashcard>>> getAll() async {
    getAllCalls++;
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<Flashcard?>> get(String id) async {
    getCalls++;
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<void>> create(Flashcard flashcard) async {
    createCalls++;
    _storage[flashcard.id] = flashcard;
    return Result.success(null);
  }

  @override
  bool get isOpen => true;
}

/// Repository whose reads always fail, used to prove the dashboard-facing due
/// count degrades gracefully instead of propagating an error.
class _FailingFakeFlashcardRepository extends FlashcardRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  bool get isOpen => true;

  @override
  Future<Result<List<Flashcard>>> getAll() async =>
      Result.failure('deck unavailable');
}

Flashcard _card(String id) => Flashcard(
  id: id,
  sourceId: 'src1',
  topicId: 't1',
  subjectId: 'sub1',
  front: 'Q-$id',
  back: 'A-$id',
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

void main() {
  group('Flashcard Providers', () {
    late _RecordingFakeReviewStateRepository states;
    late _RecordingFakeFlashcardRepository fakeRepo;

    setUp(() {
      states = _RecordingFakeReviewStateRepository();
      fakeRepo = _RecordingFakeFlashcardRepository(states);
    });

    List<Override> overridesFor(FlashcardRepository repo) => [
      flashcardRepoProvider.overrideWithValue(repo),
      flashcardReviewStateRepoProvider.overrideWithValue(states),
      studentIdValueProvider.overrideWithValue('student-a'),
    ];

    test('flashcardRepoProvider returns a FlashcardRepository', () {
      final container = ProviderContainer(
        overrides: [flashcardRepoProvider.overrideWithValue(fakeRepo)],
      );
      addTearDown(container.dispose);
      final repo = container.read(flashcardRepoProvider);
      expect(repo, isA<FlashcardRepository>());
    });

    test('flashcardReviewServiceProvider uses the injected repo when getting '
        'due flashcards', () async {
      await fakeRepo.create(_card('fc1'));

      final container = ProviderContainer(overrides: overridesFor(fakeRepo));
      final service = container.read(flashcardReviewServiceProvider);

      expect(fakeRepo.getAllCalls, 0);
      final result = await service.getDueFlashcards();

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
      expect(
        fakeRepo.getAllCalls,
        1,
        reason: 'service must invoke the injected repo getAll',
      );
    });

    test('flashcardReviewServiceProvider records a review through the '
        'injected state repository', () async {
      await fakeRepo.create(_card('fc2'));

      final container = ProviderContainer(overrides: overridesFor(fakeRepo));
      final service = container.read(flashcardReviewServiceProvider);

      expect(states.storage, isEmpty);
      final result = await service.recordReview(flashcardId: 'fc2', grade: 5);

      expect(result.isSuccess, isTrue);
      expect(fakeRepo.getCalls, 1);
      expect(
        states.storage,
        contains(FlashcardReviewState.keyFor('student-a', 'fc2')),
      );
    });

    test('flashcardRepoProvider returns the same instance across reads '
        '(singleton identity)', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final first = container.read(flashcardRepoProvider);
      final second = container.read(flashcardRepoProvider);
      expect(
        identical(first, second),
        isTrue,
        reason: 'reads of the same provider must return the same instance',
      );
    });

    test('studyGuideRepoProvider returns StudyGuideRepository', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final repo = container.read(studyGuideRepoProvider);
      expect(repo, isA<StudyGuideRepository>());
    });

    test('conceptMapRepoProvider returns ConceptMapRepository', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final repo = container.read(conceptMapRepoProvider);
      expect(repo, isA<ConceptMapRepository>());
    });

    test('flashcardDueCountProvider counts only due cards through the '
        'injected repository', () async {
      await fakeRepo.create(_card('due'));
      await fakeRepo.create(_card('scheduled'));
      await states.saveState(
        FlashcardReviewState(
          studentId: 'student-a',
          cardId: 'scheduled',
          nextReview: DateTime.now().add(const Duration(days: 7)),
          updatedAt: DateTime(2020),
        ),
      );

      final container = ProviderContainer(overrides: overridesFor(fakeRepo));
      addTearDown(container.dispose);

      final count = await container.read(flashcardDueCountProvider.future);

      expect(
        count,
        1,
        reason: 'only the card with no next review date is due today',
      );
      expect(
        fakeRepo.getAllCalls,
        greaterThan(0),
        reason: 'due count must read through the injected repository',
      );
    });

    test('flashcardDueCountProvider refreshes after a review when invalidated '
        '(as the review screen does)', () async {
      await fakeRepo.create(_card('fc1'));
      await fakeRepo.create(_card('fc2'));

      final container = ProviderContainer(overrides: overridesFor(fakeRepo));
      addTearDown(container.dispose);

      expect(await container.read(flashcardDueCountProvider.future), 2);

      final service = container.read(flashcardReviewServiceProvider);
      final review = await service.recordReview(flashcardId: 'fc1', grade: 5);
      expect(review.isSuccess, isTrue);

      container.invalidate(flashcardDueCountProvider);

      expect(
        await container.read(flashcardDueCountProvider.future),
        1,
        reason:
            'the reviewed card is scheduled in the future, so only one '
            'card remains due after invalidation',
      );
    });

    test('flashcardDueCountProvider degrades to 0 when the repository fails '
        'instead of throwing into the dashboard', () async {
      final failing = _FailingFakeFlashcardRepository();
      final container = ProviderContainer(
        overrides: [
          flashcardRepoProvider.overrideWithValue(failing),
          flashcardReviewStateRepoProvider.overrideWithValue(states),
          studentIdValueProvider.overrideWithValue('student-a'),
        ],
      );
      addTearDown(container.dispose);

      final count = await container.read(flashcardDueCountProvider.future);

      expect(count, 0);
    });
  });
}
