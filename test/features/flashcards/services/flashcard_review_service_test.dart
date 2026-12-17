import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_review_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

class _FakeFlashcardRepository extends FlashcardRepository {
  final Map<String, Flashcard> _storage = {};

  /// When non-null, [save] fails with this error without persisting,
  /// simulating a failed Hive write (e.g. box not open / disk full).
  String? saveFailure;

  /// When true, [save] fails with a null error, simulating a repository
  /// that reports failure without a cause.
  bool saveFailsWithNullError = false;

  /// When non-null, [get] fails with this error, simulating an
  /// unreadable deck (e.g. box not open).
  String? getFailure;

  /// When non-null, [getAll] fails with this error without returning cards,
  /// simulating an unavailable deck (e.g. box not open).
  String? getAllFailure;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Flashcard>>> getAll() async {
    if (getAllFailure != null) {
      return Result.failure(getAllFailure);
    }
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<Flashcard?>> get(String id) async {
    if (getFailure != null) {
      return Result.failure(getFailure);
    }
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<void>> save(String key, Flashcard item) async {
    if (saveFailsWithNullError) {
      return Result.failure(null);
    }
    if (saveFailure != null) {
      return Result.failure(saveFailure);
    }
    _storage[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Flashcard flashcard) async {
    _storage[flashcard.id] = flashcard;
    return Result.success(null);
  }

  @override
  Future<Result<List<Flashcard>>> getBySource(String sourceId) async {
    return Result.success(
      _storage.values.where((f) => f.sourceId == sourceId).toList(),
    );
  }

  @override
  Future<Result<List<Flashcard>>> getByTopic(String topicId) async {
    return Result.success(
      _storage.values.where((f) => f.topicId == topicId).toList(),
    );
  }

  @override
  Future<Result<List<Flashcard>>> getBySubject(String subjectId) async {
    return Result.success(
      _storage.values.where((f) => f.subjectId == subjectId).toList(),
    );
  }

  @override
  Future<Result<List<Flashcard>>> getDueForReview({DateTime? asOf}) async {
    final reviewDate = asOf ?? DateTime.now();
    return Result.success(
      _storage.values.where((f) {
        final nextReview = f.nextReview;
        return nextReview == null || nextReview.isBefore(reviewDate);
      }).toList(),
    );
  }
}

Flashcard _createFlashcard({
  String id = 'fc_1',
  String sourceId = 'src_1',
  String topicId = 'topic_1',
  String subjectId = 'sub_1',
  DateTime? nextReview,
  String? srDataJson,
  DateTime? updatedAt,
  double mastery = 0.0,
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
    updatedAt: updatedAt ?? now,
    nextReview: nextReview,
    mastery: mastery,
    srDataJson: srDataJson,
  );
}

void main() {
  group('FlashcardReviewService', () {
    late _FakeFlashcardRepository repo;
    late FlashcardReviewService service;

    setUp(() {
      repo = _FakeFlashcardRepository();
      service = FlashcardReviewService(flashcardRepository: repo);
    });

    group('getDueFlashcards', () {
      test('returns all flashcards when none have nextReview', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await repo.create(_createFlashcard(id: 'fc_2'));

        final result = await service.getDueFlashcards();
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 2);
      });

      test('returns only due flashcards', () async {
        await repo.create(
          _createFlashcard(id: 'fc_1', nextReview: DateTime(2020, 1, 1)),
        );
        await repo.create(
          _createFlashcard(id: 'fc_2', nextReview: DateTime(2099, 1, 1)),
        );

        final result = await service.getDueFlashcards(
          asOf: DateTime(2026, 7, 23),
        );
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 1);
        expect(result.data?.first.id, 'fc_1');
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
        await repo.create(
          _createFlashcard(id: 'fc_1', nextReview: DateTime(2026, 8, 1)),
        );
        await repo.create(
          _createFlashcard(id: 'fc_2', nextReview: DateTime(2026, 7, 1)),
        );

        final result = await service.getDueFlashcards(
          asOf: DateTime(2026, 9, 1),
        );
        expect(result.data?.first.id, 'fc_2');
        expect(result.data?.last.id, 'fc_1');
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
    });

    group('recordReview', () {
      test('updates SR data and nextReview on flashcard', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_1')).data!;
        expect(updated.nextReview, isNotNull);
        expect(updated.nextReview!.isAfter(DateTime.now()), isTrue);
        expect(updated.srDataJson, isNotNull);
        expect(updated.mastery, 0.85);
      });

      test('keeps the legacy interval when srDataJson is null but nextReview is set',
          () async {
        final now = DateTime.now();
        await repo.create(
          _createFlashcard(
            id: 'fc_legacy',
            nextReview: now.add(const Duration(days: 10)),
            updatedAt: now.subtract(const Duration(days: 1)),
            mastery: 0.85,
          ),
        );

        final result = await service.recordReview(
          flashcardId: 'fc_legacy',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_legacy')).data!;
        expect(
          updated.nextReview!.difference(now),
          greaterThan(const Duration(days: 10)),
          reason: 'SM-2 must grow the persisted 10-day interval, '
              'not restart the card at the 1-day interval',
        );
        final reloaded = QuestionSRData.fromJson(
          jsonDecode(updated.srDataJson!) as Map<String, dynamic>,
        );
        expect(reloaded.repetitions, greaterThan(3));
        expect(reloaded.reviewLog, hasLength(2));
      });

      test('a genuinely new card still starts at the 1-day interval',
          () async {
        final now = DateTime.now();
        await repo.create(_createFlashcard(id: 'fc_new'));

        final result = await service.recordReview(
          flashcardId: 'fc_new',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_new')).data!;
        expect(
          updated.nextReview!.difference(now).inHours,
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
          repo.saveFailure = 'Failed to put: box not open';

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
        final before = (await repo.get('fc_1')).data!;

        repo.saveFailure = 'Failed to put: disk full';
        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 5,
        );

        expect(result.isFailure, isTrue);
        final after = (await repo.get('fc_1')).data!;
        expect(after.nextReview, before.nextReview);
        expect(after.srDataJson, before.srDataJson);
        expect(after.mastery, before.mastery);
      });

      test('maps grade 5 to mastery 1.0', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await service.recordReview(flashcardId: 'fc_1', grade: 5);

        final updated = (await repo.get('fc_1')).data!;
        expect(updated.mastery, 1.0);
      });

      test('maps grade 3 to mastery 0.65', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await service.recordReview(flashcardId: 'fc_1', grade: 3);

        final updated = (await repo.get('fc_1')).data!;
        expect(updated.mastery, 0.65);
      });

      test('maps grade 0 to mastery 0.0', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await service.recordReview(flashcardId: 'fc_1', grade: 0);

        final updated = (await repo.get('fc_1')).data!;
        expect(updated.mastery, 0.0);
      });

      test('preserves the existing review log and appends the new entry',
          () async {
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
        await repo.create(
          _createFlashcard(
            id: 'fc_1',
            srDataJson: jsonEncode(seedData.toJson()),
          ),
        );

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 5,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_1')).data!;
        final reloaded = QuestionSRData.fromJson(
          jsonDecode(updated.srDataJson!) as Map<String, dynamic>,
        );
        expect(reloaded.reviewLog, hasLength(2));
        expect(reloaded.reviewLog.first.grade, 4);
        expect(reloaded.reviewLog.first.timestamp, seededAt);
        expect(reloaded.reviewLog.last.grade, 5);
      });

      test('loads a legacy payload without a log as an empty log', () async {
        await repo.create(
          _createFlashcard(
            id: 'fc_1',
            srDataJson: '{"r":1,"ef":2.5,"pi":86400000,"lr":1750000000000}',
          ),
        );

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_1')).data!;
        final reloaded = QuestionSRData.fromJson(
          jsonDecode(updated.srDataJson!) as Map<String, dynamic>,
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

      test('returns a failure instead of throwing on a null-error save failure',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        repo.saveFailsWithNullError = true;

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
        await repo.create(
          _createFlashcard(
            id: 'fc_1',
            subjectId: 'sub_1',
            nextReview: DateTime(2020, 1, 1),
          ),
        );
        await repo.create(
          _createFlashcard(
            id: 'fc_2',
            subjectId: 'sub_1',
            nextReview: DateTime(2099, 1, 1),
          ),
        );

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
          await repo.create(_createFlashcard(
            id: 'fc_$i',
            nextReview: DateTime(2020, 1, i + 1),
          ));
        }
      }

      FlashcardReviewService serviceWithLimit(int limit) =>
          FlashcardReviewService(
            flashcardRepository: repo,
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
            studentId: studentId,
          );

      test('two student ids keep independent due dates and mastery', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await forStudent('student-a').recordReview(flashcardId: 'fc_1', grade: 5);

        var card = (await repo.get('fc_1')).data!;
        final stateA = card.reviewStateFor('student-a');
        expect(stateA.mastery, 1.0);
        expect(stateA.nextReview, isNotNull);
        expect(card.reviewStateFor('student-b').nextReview, isNull);
        expect(card.reviewStateFor('student-b').mastery, 0.0);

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

        card = (await repo.get('fc_1')).data!;
        expect(card.reviewStateFor('student-a').mastery, 1.0);
        expect(card.reviewStateFor('student-a').nextReview, stateA.nextReview);
        expect(card.reviewStateFor('student-b').mastery, 0.0);
        expect(
          card.reviewStateFor('student-b').nextReview,
          isNot(stateA.nextReview),
        );
      });

      test('legacy state is inherited until a student reviews, then kept',
          () async {
        final legacyNext = DateTime(2099, 1, 1);
        await repo.create(
          _createFlashcard(
            id: 'fc_legacy',
            nextReview: legacyNext,
            mastery: 0.85,
            srDataJson: '{"r":2,"ef":2.5,"pi":86400000,"lr":1750000000000}',
          ),
        );

        await forStudent('student-a').recordReview(
          flashcardId: 'fc_legacy',
          grade: 5,
        );

        final card = (await repo.get('fc_legacy')).data!;
        expect(
          card.nextReview,
          legacyNext,
          reason: 'the legacy fields stay untouched as the migration source',
        );
        expect(card.mastery, 0.85);
        expect(card.reviewStateFor('student-a').mastery, 1.0);
        expect(card.reviewStateFor('student-a').nextReview, isNot(legacyNext));

        // A student who never reviewed still inherits the original state.
        expect(card.reviewStateFor('student-b').nextReview, legacyNext);
        expect(card.reviewStateFor('student-b').mastery, 0.85);
      });
    });
  });
}
