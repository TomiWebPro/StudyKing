import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_review_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

/// In-memory per-student state store: the one source the repository due
/// queries and the review service both read.
class _FakeReviewStateRepository extends FlashcardReviewStateRepository {
  final Map<String, FlashcardReviewState> storage = {};

  /// When non-null, [saveState] fails with this error without persisting.
  String? saveFailure;

  /// When true, [saveState] fails with a null error.
  bool saveFailsWithNullError = false;

  /// When non-null, reads fail with this error.
  String? getFailure;

  @override
  Future<Result<FlashcardReviewState?>> getState(
    String studentId,
    String cardId,
  ) async {
    if (getFailure != null) return Result.failure(getFailure);
    return Result.success(
      storage[FlashcardReviewState.keyFor(studentId, cardId)],
    );
  }

  @override
  Future<Result<void>> saveState(FlashcardReviewState state) async {
    if (saveFailsWithNullError) return Result.failure(null);
    if (saveFailure != null) return Result.failure(saveFailure);
    storage[state.storageKey] = state;
    return Result.success(null);
  }

  @override
  Future<Result<Map<String, FlashcardReviewState>>> getAllForStudent(
    String studentId,
  ) async {
    if (getFailure != null) return Result.failure(getFailure);
    return Result.success({
      for (final state in storage.values)
        if (state.studentId == studentId) state.cardId: state,
    });
  }
}

class _FakeFlashcardRepository extends FlashcardRepository {
  _FakeFlashcardRepository(this.states)
    : super(reviewStateRepository: states);

  final _FakeReviewStateRepository states;
  final Map<String, Flashcard> _storage = {};

  /// When non-null, [get] fails with this error.
  String? getFailure;

  /// When non-null, [getAll] fails with this error.
  String? getAllFailure;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Flashcard>>> getAll() async {
    if (getAllFailure != null) return Result.failure(getAllFailure);
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<Flashcard?>> get(String id) async {
    if (getFailure != null) return Result.failure(getFailure);
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<void>> create(Flashcard flashcard) async {
    _storage[flashcard.id] = flashcard;
    return Result.success(null);
  }
}

Flashcard _createFlashcard({
  String id = 'fc_1',
  String sourceId = 'src_1',
  String topicId = 'topic_1',
  String subjectId = 'sub_1',
}) {
  final now = DateTime(2026, 7, 23);
  return Flashcard(
    id: id,
    sourceId: sourceId,
    topicId: topicId,
    subjectId: subjectId,
    front: 'What is $id?',
    back: 'Answer for $id',
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('FlashcardReviewService', () {
    late _FakeFlashcardRepository repo;
    late _FakeReviewStateRepository states;
    late FlashcardReviewService service;

    setUp(() {
      states = _FakeReviewStateRepository();
      repo = _FakeFlashcardRepository(states);
      service = FlashcardReviewService(
        flashcardRepository: repo,
        reviewStateRepository: states,
        studentId: 'student-a',
      );
    });

    Future<void> seedState(
      String cardId, {
      String studentId = 'student-a',
      DateTime? nextReview,
      String? srDataJson,
      double mastery = 0.0,
      DateTime? updatedAt,
    }) => states.saveState(
      FlashcardReviewState(
        studentId: studentId,
        cardId: cardId,
        nextReview: nextReview,
        srDataJson: srDataJson,
        mastery: mastery,
        updatedAt: updatedAt ?? DateTime(2026, 7, 23),
      ),
    );

    test('rejects an empty student id instead of reviewing anonymously', () {
      expect(
        () => FlashcardReviewService(
          flashcardRepository: repo,
          reviewStateRepository: states,
          studentId: '',
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    group('getDueFlashcards', () {
      test('returns all flashcards when no state exists', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await repo.create(_createFlashcard(id: 'fc_2'));

        final result = await service.getDueFlashcards();
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 2);
      });

      test('returns only due flashcards', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await repo.create(_createFlashcard(id: 'fc_2'));
        await seedState('fc_1', nextReview: DateTime(2020, 1, 1));
        await seedState('fc_2', nextReview: DateTime(2099, 1, 1));

        final result = await service.getDueFlashcards(
          asOf: DateTime(2026, 7, 23),
        );
        expect(result.isSuccess, isTrue);
        expect(result.data?.map((c) => c.id), ['fc_1']);
      });

      test('filters by subjectId', () async {
        await repo.create(_createFlashcard(id: 'fc_1', subjectId: 'sub_1'));
        await repo.create(_createFlashcard(id: 'fc_2', subjectId: 'sub_2'));

        final result = await service.getDueFlashcards(subjectId: 'sub_1');
        expect(result.data?.length, 1);
        expect(result.data?.first.subjectId, 'sub_1');
      });

      test('filters by topicId', () async {
        await repo.create(_createFlashcard(id: 'fc_1', topicId: 't_1'));
        await repo.create(_createFlashcard(id: 'fc_2', topicId: 't_2'));

        final result = await service.getDueFlashcards(topicId: 't_1');
        expect(result.data?.length, 1);
        expect(result.data?.first.topicId, 't_1');
      });

      test('sorts by nextReview ascending', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await repo.create(_createFlashcard(id: 'fc_2'));
        await seedState('fc_1', nextReview: DateTime(2026, 8, 1));
        await seedState('fc_2', nextReview: DateTime(2026, 7, 1));

        final result = await service.getDueFlashcards(
          asOf: DateTime(2026, 9, 1),
        );
        expect(result.data?.map((c) => c.id), ['fc_2', 'fc_1']);
      });

      test(
        'propagates a deck read failure instead of reporting no cards due',
        () async {
          repo.getAllFailure = 'Failed to open flashcards box';

          final result = await service.getDueFlashcards();

          expect(result.isFailure, isTrue);
          expect(result.error, contains('box'));
          expect(
            result.data,
            isNull,
            reason: 'a broken deck must not look like an empty deck',
          );
        },
      );

      test('propagates a state read failure instead of reporting no cards '
          'due', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        states.getFailure = 'Failed to open review-state box';

        final result = await service.getDueFlashcards();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('review-state'));
        expect(result.data, isNull);
      });
    });

    group('recordReview', () {
      test('stores SR data, nextReview and mastery for the student', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final state = await states.getState('student-a', 'fc_1');
        expect(state.data!.nextReview, isNotNull);
        expect(state.data!.nextReview!.isAfter(DateTime.now()), isTrue);
        expect(state.data!.srDataJson, isNotNull);
        expect(state.data!.mastery, 0.85);
        expect(state.data!.studentId, 'student-a');
        expect(state.data!.cardId, 'fc_1');
      });

      test('never writes review state onto the shared card', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await service.recordReview(flashcardId: 'fc_1', grade: 5);

        final card = (await repo.get('fc_1')).data!;
        expect(card.nextReview, isNull);
        expect(card.mastery, 0.0);
        expect(card.srDataJson, isNull);
        expect(card.reviewStatesByStudent, isEmpty);
      });

      test(
        'keeps the legacy interval when srDataJson is null but nextReview '
        'is set',
        () async {
          final now = DateTime.now();
          await repo.create(_createFlashcard(id: 'fc_legacy'));
          await seedState(
            'fc_legacy',
            nextReview: now.add(const Duration(days: 10)),
            updatedAt: now.subtract(const Duration(days: 1)),
            mastery: 0.85,
          );

          final result = await service.recordReview(
            flashcardId: 'fc_legacy',
            grade: 4,
          );
          expect(result.isSuccess, isTrue);

          final state = (await states.getState('student-a', 'fc_legacy')).data!;
          expect(
            state.nextReview!.difference(now),
            greaterThan(const Duration(days: 10)),
            reason:
                'SM-2 must grow the persisted 10-day interval, '
                'not restart the card at the 1-day interval',
          );
          final reloaded = QuestionSRData.fromJson(
            jsonDecode(state.srDataJson!) as Map<String, dynamic>,
          );
          expect(reloaded.repetitions, greaterThan(3));
          expect(reloaded.reviewLog, hasLength(2));
        },
      );

      test('a genuinely new card still starts at the 1-day interval', () async {
        final now = DateTime.now();
        await repo.create(_createFlashcard(id: 'fc_new'));

        final result = await service.recordReview(
          flashcardId: 'fc_new',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final state = (await states.getState('student-a', 'fc_new')).data!;
        expect(
          state.nextReview!.difference(now).inHours,
          inInclusiveRange(23, 25),
        );
      });

      test('returns failure for non-existent flashcard', () async {
        final result = await service.recordReview(
          flashcardId: 'none',
          grade: 3,
        );
        expect(result.isFailure, isTrue);
      });

      test(
        'propagates save failure instead of masking it as success',
        () async {
          await repo.create(_createFlashcard(id: 'fc_1'));
          states.saveFailure = 'Failed to put: box not open';

          final result = await service.recordReview(
            flashcardId: 'fc_1',
            grade: 4,
          );

          expect(result.isFailure, isTrue);
          expect(result.error, contains('box not open'));
        },
      );

      test('does not persist SR state when the save fails', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await seedState(
          'fc_1',
          nextReview: DateTime(2026, 8, 1),
          srDataJson: '{"r":1}',
          mastery: 0.4,
        );
        final before = (await states.getState('student-a', 'fc_1')).data!;

        states.saveFailure = 'Failed to put: disk full';
        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 5,
        );

        expect(result.isFailure, isTrue);
        final after = (await states.getState('student-a', 'fc_1')).data!;
        expect(after.nextReview, before.nextReview);
        expect(after.srDataJson, before.srDataJson);
        expect(after.mastery, before.mastery);
      });

      test('maps grade 5 to mastery 1.0', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await service.recordReview(flashcardId: 'fc_1', grade: 5);

        expect(
          (await states.getState('student-a', 'fc_1')).data!.mastery,
          1.0,
        );
      });

      test('maps grade 3 to mastery 0.65', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await service.recordReview(flashcardId: 'fc_1', grade: 3);

        expect(
          (await states.getState('student-a', 'fc_1')).data!.mastery,
          0.65,
        );
      });

      test('maps grade 0 to mastery 0.0', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await service.recordReview(flashcardId: 'fc_1', grade: 0);

        expect(
          (await states.getState('student-a', 'fc_1')).data!.mastery,
          0.0,
        );
      });

      test('preserves the existing review log and appends the new entry', () async {
        final seededAt = DateTime(2026, 7, 17);
        final seedEntry = ReviewLogEntry(
          questionId: 'fc_1',
          timestamp: seededAt,
          grade: 4,
          easeFactor: 2.5,
          interval: const Duration(days: 6),
          nextReview: seededAt.add(const Duration(days: 6)),
        );
        final seedData = QuestionSRData(
          repetitions: 1,
          easeFactor: 2.5,
          previousInterval: const Duration(days: 6),
          lastReview: seededAt,
          reviewLog: [seedEntry],
        );
        await repo.create(_createFlashcard(id: 'fc_1'));
        await seedState('fc_1', srDataJson: jsonEncode(seedData.toJson()));

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 5,
        );
        expect(result.isSuccess, isTrue);

        final state = (await states.getState('student-a', 'fc_1')).data!;
        final reloaded = QuestionSRData.fromJson(
          jsonDecode(state.srDataJson!) as Map<String, dynamic>,
        );
        expect(reloaded.reviewLog, hasLength(2));
        expect(reloaded.reviewLog.first.grade, 4);
        expect(reloaded.reviewLog.first.timestamp, seededAt);
        expect(reloaded.reviewLog.last.grade, 5);
      });

      test('loads a legacy payload without a log as an empty log', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await seedState(
          'fc_1',
          srDataJson: '{"r":1,"ef":2.5,"pi":86400000,"lr":1750000000000}',
        );

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final state = (await states.getState('student-a', 'fc_1')).data!;
        final reloaded = QuestionSRData.fromJson(
          jsonDecode(state.srDataJson!) as Map<String, dynamic>,
        );
        expect(reloaded.repetitions, greaterThanOrEqualTo(1));
        expect(reloaded.reviewLog, hasLength(1));
      });

      test('surfaces the repository error when the read fails', () async {
        repo.getFailure = 'flashcards box not open';

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('box not open'));
      });

      test('surfaces the state error when the state read fails', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        states.getFailure = 'review-state box not open';

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('review-state'));
      });

      test('returns a failure instead of throwing on a null-error save failure', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        states.saveFailsWithNullError = true;

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );

        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
      });
    });

    group('getDueCount', () {
      test('returns correct count', () async {
        await repo.create(_createFlashcard(id: 'fc_1', subjectId: 'sub_1'));
        await repo.create(_createFlashcard(id: 'fc_2', subjectId: 'sub_1'));
        await seedState('fc_1', nextReview: DateTime(2020, 1, 1));
        await seedState('fc_2', nextReview: DateTime(2099, 1, 1));

        final result = await service.getDueCount(subjectId: 'sub_1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 1);
      });

      test('returns zero when no due flashcards', () async {
        final result = await service.getDueCount(subjectId: 'empty');
        expect(result.data, 0);
      });
    });

    group('getDueFlashcards daily limit', () {
      Future<void> seedDue(int count) async {
        for (var i = 0; i < count; i++) {
          await repo.create(_createFlashcard(id: 'fc_$i'));
          await states.saveState(
            FlashcardReviewState(
              studentId: 'student-a',
              cardId: 'fc_$i',
              nextReview: DateTime(2020, 1, i + 1),
              updatedAt: DateTime(2020, 1, i + 1),
            ),
          );
        }
      }

      FlashcardReviewService serviceWithLimit(int limit) =>
          FlashcardReviewService(
            flashcardRepository: repo,
            reviewStateRepository: states,
            studentId: 'student-a',
            dailyReviewLimit: () => limit,
          );

      test('caps the due queue at the injected daily review limit',
          () async {
        await seedDue(8);

        final result = await serviceWithLimit(5).getDueFlashcards();

        expect(result.isSuccess, isTrue);
        expect(result.data, hasLength(5));
        // Most-overdue first: the cap keeps the most urgent cards.
        expect(result.data!.first.id, 'fc_0');
        expect(result.data!.last.id, 'fc_4');
      });

      test('returns the whole queue when the limit is 0 (unlimited)',
          () async {
        await seedDue(8);

        final result = await serviceWithLimit(0).getDueFlashcards();

        expect(result.isSuccess, isTrue);
        expect(result.data, hasLength(8));
      });
    });

    group('per-student review state (#1666)', () {
      FlashcardReviewService forStudent(String studentId) =>
          FlashcardReviewService(
            flashcardRepository: repo,
            reviewStateRepository: states,
            studentId: studentId,
          );

      test('two student ids keep independent due dates and mastery', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await forStudent('student-a').recordReview(flashcardId: 'fc_1', grade: 5);

        final stateA = (await states.getState('student-a', 'fc_1')).data!;
        expect(stateA.mastery, 1.0);
        expect(stateA.nextReview, isNotNull);
        expect((await states.getState('student-b', 'fc_1')).data, isNull);

        // A has reviewed the card; B has not, so it is due only for B.
        expect(
          (await forStudent('student-b').getDueFlashcards())
              .data!
              .map((c) => c.id),
          contains('fc_1'),
        );
        expect(
          (await forStudent('student-a').getDueFlashcards())
              .data!
              .map((c) => c.id),
          isNot(contains('fc_1')),
        );

        // B's review never touches A's schedule or mastery.
        await forStudent('student-b').recordReview(flashcardId: 'fc_1', grade: 0);

        final afterA = (await states.getState('student-a', 'fc_1')).data!;
        final afterB = (await states.getState('student-b', 'fc_1')).data!;
        expect(afterA.mastery, 1.0);
        expect(afterA.nextReview, stateA.nextReview);
        expect(afterB.mastery, 0.0);
        expect(afterB.nextReview, isNot(stateA.nextReview));
      });

      test('one record per (student, card) key; a second review updates it',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await forStudent('student-a').recordReview(flashcardId: 'fc_1', grade: 2);
        final first = (await states.getState('student-a', 'fc_1')).data!;
        await forStudent('student-a').recordReview(flashcardId: 'fc_1', grade: 5);
        final second = (await states.getState('student-a', 'fc_1')).data!;

        expect(states.storage, hasLength(1));
        expect(second.mastery, 1.0);
        expect(second.updatedAt.isBefore(first.updatedAt), isFalse);
      });
    });
  });
}
