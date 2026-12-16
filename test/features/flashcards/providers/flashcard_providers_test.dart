import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider;
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionEngineProvider;
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart'
    show sessionRepositoryProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _RecordingMasteryService extends MasteryGraphService {
  int calls = 0;

  @override
  Future<Result<void>> recordTopicAttempt({
    required String studentId,
    required String topicId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
  }) async {
    calls++;
    return Result.success(null);
  }
}

class _RecordingSessionRepository extends SessionRepository {
  final List<Session> saved = [];

  @override
  Future<Result<void>> save(String key, Session session) async {
    saved.add(session);
    return Result.success(null);
  }
}

class _FixedStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('student-1');
}

class _CountingEngine extends SpacedRepetitionEngine {
  int scheduleCalls = 0;

  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
  }) {
    scheduleCalls++;
    return super.scheduleReview(
      questionId: questionId,
      grade: grade,
      currentData: currentData,
      now: now,
    );
  }
}

/// A hand-written recording fake for [FlashcardRepository].
/// Beyond the construction-only behavior of the old fake, it tracks which
/// repository methods were actually invoked so tests can assert that the
/// downstream service truly uses the injected dependency.
class _RecordingFakeFlashcardRepository extends FlashcardRepository {
  final Map<String, Flashcard> _storage = {};

  int getAllCalls = 0;
  int getCalls = 0;
  int saveCalls = 0;
  int createCalls = 0;
  final List<String> savedKeys = [];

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
  Future<Result<void>> save(String key, Flashcard item) async {
    saveCalls++;
    savedKeys.add(key);
    _storage[key] = item;
    return Result.success(null);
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

void main() {
  group('Flashcard Providers', () {
    test('flashcardRepoProvider returns a FlashcardRepository', () {
      final container = ProviderContainer(
        overrides: [
          flashcardRepoProvider.overrideWithValue(
            _RecordingFakeFlashcardRepository(),
          ),
        ],
      );
      final repo = container.read(flashcardRepoProvider);
      expect(repo, isA<FlashcardRepository>());
    });

    test('flashcardReviewServiceProvider uses the injected repo when getting '
        'due flashcards', () async {
      final fakeRepo = _RecordingFakeFlashcardRepository();
      await fakeRepo.create(
        Flashcard(
          id: 'fc1',
          sourceId: 'src1',
          topicId: 't1',
          subjectId: 'sub1',
          front: 'Q',
          back: 'A',
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
        ),
      );

      final container = ProviderContainer(
        overrides: [flashcardRepoProvider.overrideWithValue(fakeRepo)],
      );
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

    test('flashcardReviewServiceProvider records a review through the injected '
        'repo save', () async {
      final fakeRepo = _RecordingFakeFlashcardRepository();
      await fakeRepo.create(
        Flashcard(
          id: 'fc2',
          sourceId: 'src1',
          topicId: 't1',
          subjectId: 'sub1',
          front: 'Q',
          back: 'A',
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
        ),
      );

      final masteryService = _RecordingMasteryService();
      final sessionRepo = _RecordingSessionRepository();
      final engine = _CountingEngine();

      final container = ProviderContainer(
        overrides: [
          flashcardRepoProvider.overrideWithValue(fakeRepo),
          masteryGraphServiceProvider.overrideWithValue(masteryService),
          sessionRepositoryProvider.overrideWithValue(sessionRepo),
          studentIdServiceProvider.overrideWithValue(_FixedStudentIdService()),
          spacedRepetitionEngineProvider.overrideWithValue(engine),
        ],
      );
      final service = container.read(flashcardReviewServiceProvider);

      expect(fakeRepo.saveCalls, 0);
      final result = await service.recordReview(flashcardId: 'fc2', grade: 5);

      expect(result.isSuccess, isTrue);
      expect(fakeRepo.getCalls, 1);
      expect(fakeRepo.saveCalls, 1);
      expect(fakeRepo.savedKeys, contains('fc2'));
      expect(
        engine.scheduleCalls,
        1,
        reason: 'the provider must reuse the shared SM-2 engine',
      );
      expect(
        masteryService.calls,
        1,
        reason: 'the review must reach the shared mastery graph',
      );
      expect(
        sessionRepo.saved,
        hasLength(1),
        reason: 'the review must count as study time',
      );
    });

    test('flashcardRepoProvider returns the same instance across reads '
        '(singleton identity)', () {
      final container = ProviderContainer();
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
      final repo = container.read(studyGuideRepoProvider);
      expect(repo, isA<StudyGuideRepository>());
    });

    test('conceptMapRepoProvider returns ConceptMapRepository', () {
      final container = ProviderContainer();
      final repo = container.read(conceptMapRepoProvider);
      expect(repo, isA<ConceptMapRepository>());
    });

    test('flashcardDueCountProvider counts only due cards through the injected '
        'repository', () async {
      final fakeRepo = _RecordingFakeFlashcardRepository();
      await fakeRepo.create(
        Flashcard(
          id: 'due',
          sourceId: 'src1',
          topicId: 't1',
          subjectId: 'sub1',
          front: 'Q',
          back: 'A',
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
        ),
      );
      await fakeRepo.create(
        Flashcard(
          id: 'scheduled',
          sourceId: 'src1',
          topicId: 't1',
          subjectId: 'sub1',
          front: 'Q2',
          back: 'A2',
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
          nextReview: DateTime.now().add(const Duration(days: 7)),
        ),
      );

      final container = ProviderContainer(
        overrides: [flashcardRepoProvider.overrideWithValue(fakeRepo)],
      );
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

    test('flashcardDueCountProvider degrades to 0 when the repository fails '
        'instead of throwing into the dashboard', () async {
      final fakeRepo = _FailingFakeFlashcardRepository();
      final container = ProviderContainer(
        overrides: [flashcardRepoProvider.overrideWithValue(fakeRepo)],
      );
      addTearDown(container.dispose);

      final count = await container.read(flashcardDueCountProvider.future);

      expect(count, 0);
    });
  });
}
