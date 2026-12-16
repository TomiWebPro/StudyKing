import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/practice/data/adapters/mastery_state_adapter.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';

/// Hand-written box stub so the real [MasteryStateRepository] logic (not a
/// reimplementing subclass) is exercised against a controllable store.
class _FakeMasteryStateBox implements Box<MasteryState> {
  final Map<String, MasteryState> storage = {};
  bool failWrites = false;
  bool failReads = false;

  @override
  Iterable<MasteryState> get values => storage.values;

  @override
  MasteryState? get(dynamic key, {MasteryState? defaultValue}) {
    if (failReads) throw StateError('box closed');
    return storage[key] ?? defaultValue;
  }

  @override
  Future<void> put(dynamic key, MasteryState value) async {
    if (failWrites) throw StateError('disk full');
    storage[key.toString()] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    storage.remove(key.toString());
  }

  @override
  Future<int> clear() async {
    final count = storage.length;
    storage.clear();
    return count;
  }

  @override
  int get length => storage.length;

  @override
  bool get isOpen => true;

  @override
  String get name => 'mastery_states';

  @override
  bool get isNotEmpty => storage.isNotEmpty;

  @override
  bool get isEmpty => storage.isEmpty;

  @override
  bool containsKey(dynamic key) => storage.containsKey(key.toString());

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MasteryState _createState({
  String studentId = 's1',
  String topicId = 't1',
  String subjectId = '',
  double accuracy = 0.0,
  double reviewUrgency = 0.0,
  int totalAttempts = 0,
  MasteryLevel masteryLevel = MasteryLevel.novice,
  double readinessScore = 0.0,
}) {
  final now = DateTime(2026, 5, 12);
  return MasteryState(
    studentId: studentId,
    topicId: topicId,
    subjectId: subjectId,
    accuracy: accuracy,
    totalAttempts: totalAttempts,
    lastAttempt: now,
    lastUpdated: now,
    masteryLevel: masteryLevel,
    reviewUrgency: reviewUrgency,
    readinessScore: readinessScore,
  );
}

void main() {
  group('MasteryStateRepository', () {
    late _FakeMasteryStateBox box;
    late MasteryStateRepository repository;

    setUp(() {
      box = _FakeMasteryStateBox();
      repository = MasteryStateRepository()..attachBox(box);
    });

    group('getMasteryState', () {
      test('returns existing state when found', () async {
        final state = _createState();
        await repository.updateMasteryState(state);

        final result = await repository.getMasteryState('s1', 't1');
        expect(result.isSuccess, isTrue);
        expect(result.data?.topicId, 't1');
      });

      test('creates initial state when not found', () async {
        final result = await repository.getMasteryState('s1', 't1');
        expect(result.isSuccess, isTrue);
        expect(result.data?.studentId, 's1');
        expect(result.data?.topicId, 't1');
        expect(result.data?.accuracy, 0.0);
      });

      test('a miss returns an initial state without writing to the box',
          () async {
        final result = await repository.getMasteryState('s1', 't1');
        expect(result.isSuccess, isTrue);
        expect(box.storage, isEmpty);
      });

      test('a concurrent update between read and return is not lost',
          () async {
        final read = repository.getMasteryState('s1', 't1');
        // Runs while the getter is suspended at its first await.
        await repository.updateMasteryState(
          _createState(accuracy: 0.9, totalAttempts: 7),
        );

        final readResult = await read;
        expect(readResult.isSuccess, isTrue);
        // The getter returned the in-memory initial value, never a write...
        expect(readResult.data?.accuracy, 0.0);
        // ...so the concurrent update survives and is what the next read sees.
        expect(box.storage['s1_t1']!.accuracy, 0.9);
        final reloaded = await repository.getMasteryState('s1', 't1');
        expect(reloaded.data?.accuracy, 0.9);
        expect(reloaded.data?.totalAttempts, 7);
      });

      test('read-only lookups do not fabricate weak or due topics', () async {
        await repository.getMasteryState('s1', 't1');

        final weak = await repository.getWeakTopics('s1');
        final review = await repository.getTopicsNeedingReview('s1');
        final snapshot = await repository.getMasterySnapshot('s1');

        expect(weak.data, isEmpty);
        expect(review.data, isEmpty);
        expect(snapshot.data?['totalTopics'], 0);
        expect(box.storage, isEmpty);
      });

      test('returns distinct states for different student-topic pairs', () async {
        final result1 = await repository.getMasteryState('s1', 't1');
        final result2 = await repository.getMasteryState('s2', 't2');

        expect(result1.data?.studentId, 's1');
        expect(result1.data?.topicId, 't1');
        expect(result2.data?.studentId, 's2');
        expect(result2.data?.topicId, 't2');
      });

      test('surfaces a failed read instead of a fresh state', () async {
        box.failReads = true;

        final result = await repository.getMasteryState('s1', 't1');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('box closed'));
      });
    });

    group('updateMasteryState', () {
      test('saves and retrieves updated state', () async {
        final state = _createState(accuracy: 0.5);
        await repository.updateMasteryState(state);

        final result = await repository.getMasteryState('s1', 't1');
        expect(result.data?.accuracy, 0.5);
      });

      test('overwrites existing state', () async {
        final state1 = _createState(accuracy: 0.3);
        await repository.updateMasteryState(state1);

        final state2 = _createState(accuracy: 0.9);
        await repository.updateMasteryState(state2);

        final result = await repository.getMasteryState('s1', 't1');
        expect(result.data?.accuracy, 0.9);
      });

      test('surfaces a failed write', () async {
        box.failWrites = true;

        final result = await repository.updateMasteryState(_createState());

        expect(result.isFailure, isTrue);
        expect(result.error, contains('disk full'));
      });
    });

    group('getAllMasteryStates', () {
      test('returns all states for a student', () async {
        await repository.updateMasteryState(_createState(topicId: 't1'));
        await repository.updateMasteryState(_createState(topicId: 't2'));
        await repository.updateMasteryState(_createState(topicId: 't3'));

        final result = await repository.getAllMasteryStates('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 3);
      });

      test('excludes other students states', () async {
        await repository.updateMasteryState(_createState(topicId: 't1'));
        await repository.updateMasteryState(
            _createState(studentId: 's2', topicId: 't2'));

        final result = await repository.getAllMasteryStates('s1');
        expect(result.data?.length, 1);
      });

      test('returns empty list when no states', () async {
        final result = await repository.getAllMasteryStates('none');
        expect(result.data, isEmpty);
      });
    });

    group('getTopicsNeedingReview', () {
      test('returns topics with urgency > 0.5 sorted descending', () async {
        await repository.updateMasteryState(
            _createState(topicId: 't1', reviewUrgency: 0.8));
        await repository.updateMasteryState(
            _createState(topicId: 't2', reviewUrgency: 0.3));
        await repository.updateMasteryState(
            _createState(topicId: 't3', reviewUrgency: 0.9));
        await repository.updateMasteryState(
            _createState(topicId: 't4', reviewUrgency: 0.6));

        final result = await repository.getTopicsNeedingReview('s1');
        expect(result.data?.length, 3);
        expect(result.data![0].reviewUrgency, 0.9);
        expect(result.data![1].reviewUrgency, 0.8);
        expect(result.data![2].reviewUrgency, 0.6);
      });

      test('returns empty when none need review', () async {
        await repository.updateMasteryState(
            _createState(topicId: 't1', reviewUrgency: 0.3));
        await repository.updateMasteryState(
            _createState(topicId: 't2', reviewUrgency: 0.1));

        final result = await repository.getTopicsNeedingReview('s1');
        expect(result.data, isEmpty);
      });
    });

    group('getWeakTopics', () {
      test('returns topics with accuracy < 0.7 sorted ascending', () async {
        await repository.updateMasteryState(
            _createState(topicId: 't1', accuracy: 0.5));
        await repository.updateMasteryState(
            _createState(topicId: 't2', accuracy: 0.8));
        await repository.updateMasteryState(
            _createState(topicId: 't3', accuracy: 0.3));
        await repository.updateMasteryState(
            _createState(topicId: 't4', accuracy: 0.6));

        final result = await repository.getWeakTopics('s1');
        expect(result.data?.length, 3);
        expect(result.data![0].accuracy, 0.3);
        expect(result.data![1].accuracy, 0.5);
        expect(result.data![2].accuracy, 0.6);
      });

      test('returns empty when no weak topics', () async {
        await repository.updateMasteryState(
            _createState(topicId: 't1', accuracy: 0.9));
        await repository.updateMasteryState(
            _createState(topicId: 't2', accuracy: 0.95));

        final result = await repository.getWeakTopics('s1');
        expect(result.data, isEmpty);
      });

      test('scopes by subjectId when provided', () async {
        await repository.updateMasteryState(
            _createState(topicId: 't1', subjectId: 'math', accuracy: 0.5));
        await repository.updateMasteryState(
            _createState(topicId: 't2', subjectId: 'math', accuracy: 0.3));
        await repository.updateMasteryState(
            _createState(topicId: 't3', subjectId: 'chem', accuracy: 0.4));
        await repository.updateMasteryState(
            _createState(topicId: 't4', subjectId: 'chem', accuracy: 0.6));

        final all = await repository.getWeakTopics('s1');
        expect(all.data?.length, 4);

        final mathOnly = await repository.getWeakTopics('s1', subjectId: 'math');
        expect(mathOnly.data?.length, 2);
        expect(mathOnly.data!.every((s) => s.subjectId == 'math'), isTrue);

        final chemOnly = await repository.getWeakTopics('s1', subjectId: 'chem');
        expect(chemOnly.data?.length, 2);
        expect(chemOnly.data!.every((s) => s.subjectId == 'chem'), isTrue);
      });
    });

    group('getMasterySnapshot', () {
      test('returns aggregated stats for multiple topics', () async {
        await repository.updateMasteryState(_createState(
          topicId: 't1',
          accuracy: 0.9,
          totalAttempts: 20,
          masteryLevel: MasteryLevel.proficient,
          readinessScore: 0.8,
          reviewUrgency: 0.2,
        ));
        await repository.updateMasteryState(_createState(
          topicId: 't2',
          accuracy: 0.5,
          totalAttempts: 10,
          masteryLevel: MasteryLevel.developing,
          readinessScore: 0.4,
          reviewUrgency: 0.7,
        ));
        await repository.updateMasteryState(_createState(
          topicId: 't3',
          accuracy: 0.3,
          totalAttempts: 5,
          masteryLevel: MasteryLevel.novice,
          readinessScore: 0.2,
          reviewUrgency: 0.9,
        ));

        final result = await repository.getMasterySnapshot('s1');
        expect(result.isSuccess, isTrue);
        final snapshot = result.data!;
        expect(snapshot['totalTopics'], 3);
        expect(snapshot['masteredTopics'], 1);
        expect(snapshot['weakTopics'], 2);
        expect(snapshot['averageAccuracy'], (0.9 + 0.5 + 0.3) / 3);
        expect(snapshot['totalAttempts'], 35);
      });

      test('returns zero values when no topics', () async {
        final result = await repository.getMasterySnapshot('empty');
        expect(result.isSuccess, isTrue);
        final snapshot = result.data!;
        expect(snapshot['totalTopics'], 0);
        expect(snapshot['masteredTopics'], 0);
        expect(snapshot['weakTopics'], 0);
        expect(snapshot['averageAccuracy'], 0.0);
        expect(snapshot['totalAttempts'], 0);
        expect(snapshot['avgReadiness'], 0.0);
        expect(snapshot['avgReviewUrgency'], 0.0);
      });
    });
  });

  group('MasteryStateRepository (init with real Hive)', () {
    late MasteryStateRepository repository;
    late String hivePath;

    setUpAll(() {
      Hive.registerAdapter(MasteryStateAdapter());
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('ms_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      repository = MasteryStateRepository();
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('mastery_states');
    });

    test('init opens box and supports CRUD', () async {
      final state = MasteryState.initial(studentId: 's1', topicId: 't1');
      await repository.updateMasteryState(state);
      final result = await repository.getMasteryState('s1', 't1');
      expect(result.isSuccess, isTrue);
      expect(result.data?.topicId, 't1');
    });

    test('a miss on a real box leaves it empty', () async {
      final result = await repository.getMasteryState('s1', 't1');
      expect(result.isSuccess, isTrue);
      expect(repository.box.isEmpty, isTrue);
    });

    test('getAllMasteryStates works after init', () async {
      await repository.updateMasteryState(MasteryState.initial(studentId: 's1', topicId: 't1'));
      await repository.updateMasteryState(MasteryState.initial(studentId: 's1', topicId: 't2'));
      final result = await repository.getAllMasteryStates('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(2));
    });

    test('getMasterySnapshot works after init', () async {
      final now = DateTime.now();
      await repository.updateMasteryState(MasteryState(studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now, accuracy: 0.8, totalAttempts: 10));
      await repository.updateMasteryState(MasteryState(studentId: 's1', topicId: 't2', lastAttempt: now, lastUpdated: now, accuracy: 0.5, totalAttempts: 5));
      final result = await repository.getMasterySnapshot('s1');
      expect(result.data?['totalTopics'], 2);
      expect(result.data?['totalAttempts'], 15);
    });
  });
}
