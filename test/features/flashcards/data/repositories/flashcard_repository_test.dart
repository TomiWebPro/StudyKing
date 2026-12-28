import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/flashcards/data/adapters/flashcard_adapters.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';

late String _hivePath;
int _counter = 0;

/// Exercises the production getDueForReview path with a failing box read.
class _FailingReadFlashcardRepository extends FlashcardRepository {
  @override
  Future<Result<List<Flashcard>>> getAll() async =>
      Result.failure('simulated box read failure');
}

Flashcard _card({
  String id = 'fc1',
  String sourceId = 's1',
  String topicId = 't1',
  String subjectId = 'sub1',
}) {
  final now = DateTime(2026, 7, 23);
  return Flashcard(
    id: id,
    sourceId: sourceId,
    topicId: topicId,
    subjectId: subjectId,
    front: 'Q: $id',
    back: 'A',
    createdAt: now,
    updatedAt: now,
  );
}

/// Hand-written fake whose reads always fail, simulating a closed/corrupt box.
class _FailingGetAllRepository extends FlashcardRepository {
  @override
  Future<Result<List<Flashcard>>> getAll() async =>
      Result.failure('box closed');
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('fc_repo_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(FlashcardAdapter());
    Hive.registerAdapter(FlashcardReviewStateAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('happy path', () {
    late FlashcardRepository repo;
    late Box<Flashcard> box;
    late Box<FlashcardReviewState> stateBox;
    late FlashcardReviewStateRepository stateRepo;

    setUp(() async {
      _counter++;
      box = await Hive.openBox<Flashcard>('fc_box_$_counter');
      stateBox = await Hive.openBox<FlashcardReviewState>(
        'fc_state_box_$_counter',
      );
      stateRepo = FlashcardReviewStateRepository()..attachBox(stateBox);
      repo = FlashcardRepository(reviewStateRepository: stateRepo);
      repo.attachBox(box);
    });

    tearDown(() async {
      await box.close();
      await Hive.deleteBoxFromDisk('fc_box_$_counter');
      await stateBox.close();
      await Hive.deleteBoxFromDisk('fc_state_box_$_counter');
    });

    test('create stores a flashcard', () async {
      final result = await repo.create(_card());
      expect(result.isSuccess, isTrue);
      expect((await repo.getAll()).data!.length, 1);
    });

    test('getBySource filters by sourceId', () async {
      await repo.create(_card(id: 'fc1', sourceId: 's1'));
      await repo.create(_card(id: 'fc2', sourceId: 's2'));
      final result = await repo.getBySource('s1');
      expect(result.data!.length, 1);
      expect(result.data!.first.sourceId, 's1');
    });

    test('getByTopic filters by topicId', () async {
      await repo.create(_card(id: 'fc1', topicId: 't1'));
      await repo.create(_card(id: 'fc2', topicId: 't2'));
      final result = await repo.getByTopic('t2');
      expect(result.data!.length, 1);
    });

    test('getBySubject filters by subjectId', () async {
      await repo.create(_card(id: 'fc1', subjectId: 'sub1'));
      await repo.create(_card(id: 'fc2', subjectId: 'sub2'));
      final result = await repo.getBySubject('sub1');
      expect(result.data!.length, 1);
    });

    Future<void> state(
      String studentId,
      String cardId, {
      DateTime? nextReview,
    }) => stateRepo.saveState(
      FlashcardReviewState(
        studentId: studentId,
        cardId: cardId,
        nextReview: nextReview,
        updatedAt: DateTime(2026, 7, 23),
      ),
    );

    test('getDueForReview returns cards with no state or past nextReview',
        () async {
      await repo.create(_card(id: 'fc1'));
      await repo.create(_card(id: 'fc2'));
      await state('student-a', 'fc2', nextReview: DateTime(2099, 1, 1));
      final result =
          await repo.getDueForReview(studentId: 'student-a', asOf: DateTime(2026, 8, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data!.map((c) => c.id), ['fc1']);
    });

    test('getDueForReview on a successful empty deck returns an empty list',
        () async {
      final result = await repo.getDueForReview(studentId: 'student-1', asOf: DateTime(2026, 8, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });

    test('getDueForReview without asOf defaults to now', () async {
      await repo.create(_card(id: 'fc1'));
      await repo.create(_card(id: 'fc2'));
      await state('student-a', 'fc2', nextReview: DateTime(2099, 1, 1));
      final result = await repo.getDueForReview(studentId: 'student-a');
      expect(result.isSuccess, isTrue);
      expect(result.data!.map((c) => c.id), ['fc1']);
    });

    test('getDueForReview reads only the requested student state', () async {
      await repo.create(_card(id: 'fc1'));
      await state('student-a', 'fc1', nextReview: DateTime(2099, 1, 1));
      expect(
        (await repo.getDueForReview(studentId: 'student-a')).data,
        isEmpty,
      );
      expect(
        (await repo.getDueForReview(studentId: 'student-b')).data!.map((c) => c.id),
        ['fc1'],
      );
    });

    test('getDueForReview returns empty success for an empty box', () async {
      final result = await repo.getDueForReview(studentId: 'student-1', asOf: DateTime(2026, 8, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });

    test('getDueCount counts due cards for a subject', () async {
      await repo.create(_card(id: 'fc1', subjectId: 'sub1'));
      await repo.create(_card(id: 'fc2', subjectId: 'sub1'));
      await repo.create(_card(id: 'fc3', subjectId: 'sub2'));
      await state('student-a', 'fc2', nextReview: DateTime(2099, 1, 1));
      final result = await repo.getDueCount(
        studentId: 'student-a',
        subjectId: 'sub1',
        asOf: DateTime(2026, 8, 1),
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });

    test('deleteBySource removes only that source\'s cards', () async {
      await repo.create(_card(id: 'fc1', sourceId: 's1'));
      await repo.create(_card(id: 'fc2', sourceId: 's1'));
      await repo.create(_card(id: 'fc3', sourceId: 's2'));

      final result = await repo.deleteBySource('s1');

      expect(result.isSuccess, isTrue);
      expect(result.data, 2);
      final remaining = (await repo.getAll()).data!;
      expect(remaining.map((f) => f.id), ['fc3']);
    });

    test('deleteByTopic removes only that topic\'s cards', () async {
      await repo.create(_card(id: 'fc1', topicId: 't1'));
      await repo.create(_card(id: 'fc2', topicId: 't2'));

      final result = await repo.deleteByTopic('t1');

      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
      expect((await repo.getAll()).data!.single.id, 'fc2');
    });
  });

  group('init', () {
    test('init opens the flashcards box', () async {
      final repo = FlashcardRepository();
      if (Hive.isBoxOpen(HiveBoxNames.flashcards)) {
        await Hive.box(HiveBoxNames.flashcards).close();
        await Hive.deleteBoxFromDisk(HiveBoxNames.flashcards);
      }
      final result = await repo.init();
      expect(result.isSuccess, isTrue);
      expect(repo.isOpen, isTrue);
    });

    test('init logs a warning and fails when the box was opened with a different type', () async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = original);

      if (Hive.isBoxOpen(HiveBoxNames.flashcards)) {
        await Hive.box<Flashcard>(HiveBoxNames.flashcards).close();
        await Hive.deleteBoxFromDisk(HiveBoxNames.flashcards);
      }
      // Open as dynamic to force the type-mismatch path in init: strict
      // policy — init fails and the existing handle is left untouched.
      await Hive.openBox(HiveBoxNames.flashcards);
      try {
        final repo = FlashcardRepository();
        final result = await repo.init();

        expect(result.isFailure, isTrue);
        expect(
          logs.where((l) => l.contains('[W]') && l.contains(HiveBoxNames.flashcards)),
          isNotEmpty,
        );
      } finally {
        if (Hive.isBoxOpen(HiveBoxNames.flashcards)) {
          await Hive.box(HiveBoxNames.flashcards).close();
        }
        await Hive.deleteBoxFromDisk(HiveBoxNames.flashcards);
      }
    });
  });

  group('failure paths', () {
    test('getDueForReview returns failure (not empty success) when getAll '
        'fails', () async {
      final repo = _FailingGetAllRepository();
      final result = await repo.getDueForReview(
        studentId: 'student-a',
        asOf: DateTime(2026, 8, 1),
      );
      expect(result.isFailure, isTrue,
          reason: 'a failed read must not masquerade as no cards due');
      expect(result.data, isNull);
      expect(result.error, contains('box closed'));
    });

    test('getBySource without open box returns failure', () async {
      await Hive.close();
      final repo = FlashcardRepository();
      final result = await repo.getBySource('s1');
      expect(result.isFailure, isTrue);
    });

    test('getDueForReview propagates a failed box read (#567)', () async {
      final repo = _FailingReadFlashcardRepository();
      final result = await repo.getDueForReview(studentId: 'student-1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated box read failure'));
    });

    test('getDueForReview propagates a failed box read instead of an empty list',
        () async {
      await Hive.close();
      final repo = FlashcardRepository();
      final result = await repo.getDueForReview(studentId: 'student-1');
      expect(result.isFailure, isTrue,
          reason: 'a broken deck must not be rendered as "no cards due"');
      expect(result.error, isNotNull);
    });
  });
}
