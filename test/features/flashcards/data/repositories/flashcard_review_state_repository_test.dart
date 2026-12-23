import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/flashcards/data/adapters/flashcard_adapters.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';

late String _hivePath;

Flashcard _card({
  String id = 'fc1',
  DateTime? nextReview,
  double mastery = 0.0,
  String? srDataJson,
  Map<String, String> reviewStatesByStudent = const {},
}) {
  final now = DateTime(2026, 7, 23);
  return Flashcard(
    id: id,
    sourceId: 's1',
    topicId: 't1',
    subjectId: 'sub1',
    front: 'Q',
    back: 'A',
    createdAt: now,
    updatedAt: now,
    nextReview: nextReview,
    mastery: mastery,
    srDataJson: srDataJson,
    reviewStatesByStudent: reviewStatesByStudent,
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('fc_state_repo_test_');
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

  late Box<Flashcard> cards;
  late Box<FlashcardReviewState> states;

  setUp(() async {
    cards = await Hive.openBox<Flashcard>('cards_${DateTime.now().microsecondsSinceEpoch}');
    states = await Hive.openBox<FlashcardReviewState>(
      'states_${DateTime.now().microsecondsSinceEpoch}',
    );
  });

  tearDown(() async {
    await cards.deleteFromDisk();
    await states.deleteFromDisk();
  });

  group('review state access', () {
    test('save/get round-trips one record per (student, card)', () async {
      final repo = FlashcardReviewStateRepository()..attachBox(states);
      final state = FlashcardReviewState(
        studentId: 'student-a',
        cardId: 'fc1',
        nextReview: DateTime(2026, 8, 1),
        mastery: 0.5,
        updatedAt: DateTime(2026, 7, 23),
      );

      expect((await repo.saveState(state)).isSuccess, isTrue);
      final restored = (await repo.getState('student-a', 'fc1')).data!;
      expect(restored.mastery, 0.5);
      expect((await repo.getState('student-b', 'fc1')).data, isNull);
    });

    test('getAllForStudent returns only that student, keyed by card',
        () async {
      final repo = FlashcardReviewStateRepository()..attachBox(states);
      for (final (student, card) in [
        ('student-a', 'fc1'),
        ('student-a', 'fc2'),
        ('student-b', 'fc1'),
      ]) {
        await repo.saveState(
          FlashcardReviewState(
            studentId: student,
            cardId: card,
            updatedAt: DateTime(2026, 7, 23),
          ),
        );
      }

      final forA = (await repo.getAllForStudent('student-a')).data!;
      expect(forA.keys.toSet(), {'fc1', 'fc2'});
    });
  });

  group('legacy migration', () {
    test('card-global state moves to the current student and is cleared',
        () async {
      await cards.put(
        'k1',
        _card(
          nextReview: DateTime(2026, 8, 1),
          mastery: 0.85,
          srDataJson: '{"r":2}',
        ),
      );

      final migrated = await FlashcardReviewStateRepository.migrateLegacyState(
        cards: cards,
        states: states,
        studentId: 'student-a',
      );

      expect(migrated, 1);
      final state = states.get(FlashcardReviewState.keyFor('student-a', 'fc1'))!;
      expect(state.nextReview, DateTime(2026, 8, 1));
      expect(state.mastery, 0.85);
      expect(state.srDataJson, '{"r":2}');
      expect(cards.get('k1')!.hasLegacyReviewState, isFalse);
    });

    test('the old per-student map is filed under its key, not the payload ids',
        () async {
      await cards.put(
        'k1',
        _card(
          reviewStatesByStudent: {
            'student-a':
                '{"studentId":"someone-else","cardId":"other","mastery":1.0,'
                    '"updatedAt":"2026-07-24T00:00:00.000Z"}',
          },
        ),
      );

      final migrated = await FlashcardReviewStateRepository.migrateLegacyState(
        cards: cards,
        states: states,
        studentId: 'student-a',
      );

      expect(migrated, 1);
      expect(states.keys, [FlashcardReviewState.keyFor('student-a', 'fc1')]);
      final state = states.get(FlashcardReviewState.keyFor('student-a', 'fc1'))!;
      expect(state.studentId, 'student-a');
      expect(state.cardId, 'fc1');
      expect(state.mastery, 1.0);
    });

    test('a specific map record wins over the card-global state', () async {
      await cards.put(
        'k1',
        _card(
          nextReview: DateTime(2026, 8, 1),
          mastery: 0.5,
          reviewStatesByStudent: {
            'student-a':
                '{"mastery":1.0,"updatedAt":"2026-07-24T00:00:00.000Z"}',
          },
        ),
      );

      await FlashcardReviewStateRepository.migrateLegacyState(
        cards: cards,
        states: states,
        studentId: 'student-a',
      );

      expect(states.length, 1);
      expect(
        states.get(FlashcardReviewState.keyFor('student-a', 'fc1'))!.mastery,
        1.0,
      );
    });

    test('an unreadable payload keeps the card legacy state for retry',
        () async {
      await cards.put(
        'k1',
        _card(
          mastery: 0.5,
          reviewStatesByStudent: {'student-a': 'not json'},
        ),
      );

      final migrated = await FlashcardReviewStateRepository.migrateLegacyState(
        cards: cards,
        states: states,
        studentId: 'student-a',
      );

      expect(migrated, 0);
      expect(cards.get('k1')!.hasLegacyReviewState, isTrue);
    });

    test('card-global state waits for a student id instead of being lost',
        () async {
      await cards.put('k1', _card(mastery: 0.5));

      final migrated = await FlashcardReviewStateRepository.migrateLegacyState(
        cards: cards,
        states: states,
        studentId: '',
      );

      expect(migrated, 0);
      expect(states, isEmpty);
      expect(cards.get('k1')!.mastery, 0.5);
    });

    test('a second run migrates nothing (idempotent)', () async {
      await cards.put('k1', _card(mastery: 0.5));

      expect(
        await FlashcardReviewStateRepository.migrateLegacyState(
          cards: cards,
          states: states,
          studentId: 'student-a',
        ),
        1,
      );
      expect(
        await FlashcardReviewStateRepository.migrateLegacyState(
          cards: cards,
          states: states,
          studentId: 'student-a',
        ),
        0,
      );
      expect(states.length, 1);
    });
  });
}
