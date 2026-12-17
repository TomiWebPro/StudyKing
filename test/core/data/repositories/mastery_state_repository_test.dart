import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/practice/data/adapters/mastery_state_adapter.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/errors/result.dart';

class _FakeMasteryStateRepository extends MasteryStateRepository {
  final Map<String, MasteryState> _storage = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<MasteryState>> getMasteryState(
    String studentId,
    String topicId, {
    String? subjectId,
  }) async {
    final key = '${studentId}_$topicId';
    final state = _storage[key];
    if (state != null) {
      if ((subjectId ?? '').isNotEmpty && state.subjectId.isEmpty) {
        final repaired = state.copyWith(subjectId: subjectId);
        _storage[key] = repaired;
        return Result.success(repaired);
      }
      return Result.success(state);
    }
    return Result.success(MasteryState.initial(
      studentId: studentId,
      topicId: topicId,
      subjectId: subjectId ?? '',
    ));
  }

  @override
  Future<Result<void>> updateMasteryState(MasteryState state) async {
    final key = '${state.studentId}_${state.topicId}';
    _storage[key] = state;
    return Result.success(null);
  }

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async {
    final states = _storage.values
        .where((s) => s.studentId == studentId)
        .toList();
    return Result.success(states);
  }

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) async {
    final states = _storage.values
        .where((s) => s.studentId == studentId && s.reviewUrgency > 0.5)
        .toList();
    states.sort((a, b) => b.reviewUrgency.compareTo(a.reviewUrgency));
    return Result.success(states);
  }

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    final states = _storage.values.where((s) =>
        s.studentId == studentId &&
        s.totalAttempts > 0 &&
        s.accuracy < MasteryStateRepository.weakTopicAccuracyThreshold)
        .where((s) => subjectId == null || s.subjectId == subjectId)
        .toList();
    states.sort((a, b) => a.accuracy.compareTo(b.accuracy));
    return Result.success(states);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
      String studentId) async {
    final statesResult = await getAllMasteryStates(studentId);
    if (statesResult.isFailure) return Result.failure(statesResult.error);

    final topicStates = statesResult.data!;
    final avgAccuracy = topicStates.isEmpty
        ? 0.0
        : topicStates.map((s) => s.accuracy).reduce((a, b) => a + b) /
            topicStates.length;

    final masteredTopics =
        topicStates.where((s) => s.masteryLevel.index >= 3).length;
    final weakTopics = topicStates
        .where((s) =>
            s.totalAttempts > 0 &&
            s.accuracy < MasteryStateRepository.weakTopicAccuracyThreshold)
        .length;
    final totalAttempts =
        topicStates.fold<int>(0, (sum, s) => sum + s.totalAttempts);

    DateTime? lastUpdated;
    for (final s in topicStates) {
      final stateUpdate =
          s.lastUpdated.isAfter(s.lastAttempt) ? s.lastUpdated : s.lastAttempt;
      if (lastUpdated == null || stateUpdate.isAfter(lastUpdated)) {
        lastUpdated = stateUpdate;
      }
    }

    return Result.success({
      'totalTopics': topicStates.length,
      'masteredTopics': masteredTopics,
      'weakTopics': weakTopics,
      'averageAccuracy': avgAccuracy,
      'totalAttempts': totalAttempts,
      'avgReadiness': topicStates.isEmpty
          ? 0.0
          : topicStates
                  .map((s) => s.readinessScore)
                  .reduce((a, b) => a + b) /
              topicStates.length,
      'avgReviewUrgency': topicStates.isEmpty
          ? 0.0
          : topicStates
                  .map((s) => s.reviewUrgency)
                  .reduce((a, b) => a + b) /
              topicStates.length,
      'lastUpdated': lastUpdated?.toIso8601String(),
    });
  }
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
    late _FakeMasteryStateRepository repository;

    setUp(() {
      repository = _FakeMasteryStateRepository();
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

      test('returns distinct states for different student-topic pairs', () async {
        final result1 = await repository.getMasteryState('s1', 't1');
        final result2 = await repository.getMasteryState('s2', 't2');

        expect(result1.data?.studentId, 's1');
        expect(result1.data?.topicId, 't1');
        expect(result2.data?.studentId, 's2');
        expect(result2.data?.topicId, 't2');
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
            _createState(topicId: 't1', accuracy: 0.5, totalAttempts: 10));
        await repository.updateMasteryState(
            _createState(topicId: 't2', accuracy: 0.8, totalAttempts: 10));
        await repository.updateMasteryState(
            _createState(topicId: 't3', accuracy: 0.3, totalAttempts: 10));
        await repository.updateMasteryState(
            _createState(topicId: 't4', accuracy: 0.6, totalAttempts: 10));

        final result = await repository.getWeakTopics('s1');
        expect(result.data?.length, 3);
        expect(result.data![0].accuracy, 0.3);
        expect(result.data![1].accuracy, 0.5);
        expect(result.data![2].accuracy, 0.6);
      });

      test('excludes never-attempted topics', () async {
        await repository.updateMasteryState(
            _createState(topicId: 'untouched', accuracy: 0.0));
        await repository.updateMasteryState(
            _createState(topicId: 'struggling', accuracy: 0.2, totalAttempts: 5));

        final result = await repository.getWeakTopics('s1');
        expect(result.data?.map((s) => s.topicId), ['struggling']);
      });

      test('returns empty when no weak topics', () async {
        await repository.updateMasteryState(
            _createState(topicId: 't1', accuracy: 0.9, totalAttempts: 10));
        await repository.updateMasteryState(
            _createState(topicId: 't2', accuracy: 0.95, totalAttempts: 10));

        final result = await repository.getWeakTopics('s1');
        expect(result.data, isEmpty);
      });

      test('scopes by subjectId when provided', () async {
        await repository.updateMasteryState(_createState(
            topicId: 't1', subjectId: 'math', accuracy: 0.5,
            totalAttempts: 10));
        await repository.updateMasteryState(_createState(
            topicId: 't2', subjectId: 'math', accuracy: 0.3,
            totalAttempts: 10));
        await repository.updateMasteryState(_createState(
            topicId: 't3', subjectId: 'chem', accuracy: 0.4,
            totalAttempts: 10));
        await repository.updateMasteryState(_createState(
            topicId: 't4', subjectId: 'chem', accuracy: 0.6,
            totalAttempts: 10));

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
        expect(snapshot['lastUpdated'], isNull);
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

    test(
        'a 65%-accuracy topic is weak in both getWeakTopics and the mastery snapshot',
        () async {
      expect(MasteryStateRepository.weakTopicAccuracyThreshold, 0.7);
      final now = DateTime.now();
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 't65',
          lastAttempt: now,
          lastUpdated: now,
          accuracy: 0.65,
          totalAttempts: 10));
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 't75',
          lastAttempt: now,
          lastUpdated: now,
          accuracy: 0.75,
          totalAttempts: 10));

      final weak = await repository.getWeakTopics('s1');
      expect(weak.data!.map((s) => s.topicId), ['t65']);

      final snapshot = await repository.getMasterySnapshot('s1');
      expect(snapshot.data!['weakTopics'], weak.data!.length);
      expect(snapshot.data!['weakTopics'], 1);
    });

    test(
        'the weak boundary is strict: exactly 70% is not weak, 69% is, in both getWeakTopics and the snapshot',
        () async {
      final now = DateTime.now();
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 't70',
          lastAttempt: now,
          lastUpdated: now,
          accuracy: 0.7,
          totalAttempts: 10));
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 't69',
          lastAttempt: now,
          lastUpdated: now,
          accuracy: 0.69,
          totalAttempts: 10));

      final weak = await repository.getWeakTopics('s1');
      expect(weak.data!.map((s) => s.topicId), ['t69']);

      final snapshot = await repository.getMasterySnapshot('s1');
      expect(snapshot.data!['weakTopics'], 1);
    });

    test('a read miss leaves the box empty', () async {
      final result = await repository.getMasteryState('s1', 'ghost');

      expect(result.isSuccess, isTrue);
      expect(result.data?.topicId, 'ghost');
      expect(repository.box.isEmpty, isTrue);
    });

    test('a lookup that knows the subject repairs a stored state without one',
        () async {
      final now = DateTime.now();
      await repository.updateMasteryState(MasteryState(
          studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now));

      final result =
          await repository.getMasteryState('s1', 't1', subjectId: 'math');

      expect(result.isSuccess, isTrue);
      expect(result.data?.subjectId, 'math');
      expect(repository.box.get('s1_t1')?.subjectId, 'math');
    });

    test('never-attempted topics are not weak in getWeakTopics or the snapshot',
        () async {
      final now = DateTime.now();
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 'untouched',
          lastAttempt: now,
          lastUpdated: now));
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 'struggling',
          lastAttempt: now,
          lastUpdated: now,
          accuracy: 0.2,
          totalAttempts: 5));

      final weak = await repository.getWeakTopics('s1');
      expect(weak.data!.map((s) => s.topicId), ['struggling']);

      final snapshot = await repository.getMasterySnapshot('s1');
      expect(snapshot.data!['weakTopics'], 1);
    });

    test('the snapshot age comes from the states, not the read clock',
        () async {
      final lastUpdate = DateTime(2025, 1, 2);
      final olderAttempt = DateTime(2024, 12, 31);
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 't1',
          lastAttempt: olderAttempt,
          lastUpdated: lastUpdate,
          totalAttempts: 2));
      await repository.updateMasteryState(MasteryState(
          studentId: 's1',
          topicId: 't2',
          lastAttempt: DateTime(2024, 6, 1),
          lastUpdated: DateTime(2024, 7, 1)));

      final snapshot = await repository.getMasterySnapshot('s1');
      expect(snapshot.data!['lastUpdated'], lastUpdate.toIso8601String());
    });
  });

  group('MasteryStateRepository save-failure propagation', () {
    test('updateMasteryState surfaces a failed write', () async {
      final repository = _FailingBoxMasteryStateRepository(
        getResult: Result.success(null),
        saveResult: Result.failure('Failed to put: disk full'),
      );

      final result =
          await repository.updateMasteryState(_createState());

      expect(result.isFailure, isTrue);
      expect(result.error, contains('disk full'));
    });

    test('does not write on a read miss and returns a transient initial state',
        () async {
      final repository = _FailingBoxMasteryStateRepository(
        getResult: Result.success(null),
        saveResult: Result.failure('Failed to put: disk full'),
      );

      final result = await repository.getMasteryState('s1', 't1');

      // A miss must not save: if it did, the failing save would surface.
      expect(result.isSuccess, isTrue);
      expect(result.data?.topicId, 't1');
    });

    test('backfills a missing subjectId from the caller', () async {
      final repository = _FailingBoxMasteryStateRepository(
        getResult: Result.success(_createState(subjectId: '')),
        saveResult: Result.success(null),
      );

      final result =
          await repository.getMasteryState('s1', 't1', subjectId: 'math');

      expect(result.isSuccess, isTrue);
      expect(result.data?.subjectId, 'math');
    });

    test('getMasteryState surfaces a failed backfill write', () async {
      final repository = _FailingBoxMasteryStateRepository(
        getResult: Result.success(_createState(subjectId: '')),
        saveResult: Result.failure('Failed to put: disk full'),
      );

      final result =
          await repository.getMasteryState('s1', 't1', subjectId: 'math');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('disk full'));
    });

    test('getMasteryState surfaces a failed read instead of a fresh state',
        () async {
      final repository = _FailingBoxMasteryStateRepository(
        getResult: Result.failure('Failed to get: box closed'),
        saveResult: Result.success(null),
      );

      final result = await repository.getMasteryState('s1', 't1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('box closed'));
    });
  });
}

class _FailingBoxMasteryStateRepository extends MasteryStateRepository {
  _FailingBoxMasteryStateRepository({
    required this.getResult,
    required this.saveResult,
  });

  final Result<MasteryState?> getResult;
  final Result<void> saveResult;

  @override
  Future<Result<MasteryState?>> get(String key) async => getResult;

  @override
  Future<Result<void>> save(String key, MasteryState item) async => saveResult;
}
