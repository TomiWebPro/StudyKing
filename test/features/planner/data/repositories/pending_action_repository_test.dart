import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/core/errors/result.dart';

class _FakePendingActionRepository extends PendingActionRepository {
  final Map<String, PendingActionModel> _storage = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(PendingActionModel action) async {
    _storage[action.id] = action;
    return Result.success(null);
  }

  @override
  Future<Result<PendingActionModel?>> get(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    return Result.success(_storage.values
        .where((a) => a.studentId == studentId && a.status == 'pending')
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  static const Map<String, Set<String>> _legalTransitions = {
    'pending': {'executing', 'rejected'},
    'executing': {'pending', 'completed', 'executed-unconfirmed'},
    'executed-unconfirmed': {'rejected'},
  };

  Result<void> _transition(String id, String toStatus) {
    final action = _storage[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    final allowed = _legalTransitions[action.status] ?? const <String>{};
    if (!allowed.contains(toStatus)) {
      return Result.failure(
          'Pending action $id cannot go from ${action.status} to $toStatus');
    }
    _storage[id] = action.copyWith(status: toStatus);
    return Result.success(null);
  }

  @override
  Future<Result<void>> markCompleted(String id) async =>
      _transition(id, 'completed');

  @override
  Future<Result<void>> markExecutedUnconfirmed(String id) async =>
      _transition(id, 'executed-unconfirmed');

  @override
  Future<Result<void>> markExecuting(String id) async =>
      _transition(id, 'executing');

  @override
  Future<Result<void>> markPending(String id) async =>
      _transition(id, 'pending');

  @override
  Future<Result<void>> markRejected(String id) async =>
      _transition(id, 'rejected');

  @override
  Future<Result<void>> delete(String id) async {
    _storage.remove(id);
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearAll(String studentId) async {
    final actions = _storage.values
        .where((a) => a.studentId == studentId)
        .toList();
    for (final action in actions) {
      _storage.remove(action.id);
    }
    return Result.success(null);
  }

  @override
  Future<Result<bool>> hasPending(String studentId) async {
    return Result.success(_storage.values
        .any((a) => a.studentId == studentId && a.status == 'pending'));
  }
}

PendingActionModel createTestAction({
  String id = 'action-1',
  String studentId = 'student-1',
  String actionType = 'schedule',
  String topicTitle = 'Algebra',
  String? sessionId,
  Map<String, dynamic> payload = const {},
  DateTime? createdAt,
  String status = 'pending',
}) {
  return PendingActionModel(
    id: id,
    studentId: studentId,
    actionType: actionType,
    topicTitle: topicTitle,
    sessionId: sessionId,
    payload: payload,
    createdAt: createdAt,
    status: status,
  );
}

void main() {
  group('PendingActionRepository', () {
    late _FakePendingActionRepository repository;

    setUp(() {
      repository = _FakePendingActionRepository();
    });

    group('save', () {
      test('stores a pending action', () async {
        final action = createTestAction();
        await repository.create(action);
        final stored = await repository.get('action-1');
        expect(stored.data, isNotNull);
        expect(stored.data?.actionType, 'schedule');
      });

      test('overwrites existing action with same id', () async {
        await repository.create(createTestAction(actionType: 'schedule'));
        await repository.create(createTestAction(actionType: 'reschedule'));
        expect((await repository.get('action-1')).data?.actionType, 'reschedule');
      });
    });

    group('get', () {
      test('returns null for non-existent action', () async {
        expect((await repository.get('none')).data, isNull);
      });

      test('returns stored action', () async {
        await repository.create(createTestAction());
        final result = await repository.get('action-1');
        expect(result.data?.id, 'action-1');
        expect(result.data?.status, 'pending');
      });
    });

    group('getPending', () {
      test('returns pending actions sorted by createdAt descending', () async {
        final earlier = DateTime(2024, 1, 1);
        final later = DateTime(2024, 6, 1);
        await repository.create(createTestAction(
          id: 'a1', studentId: 's1', createdAt: earlier));
        await repository.create(createTestAction(
          id: 'a2', studentId: 's1', createdAt: later));
        await repository.create(createTestAction(
          id: 'a3', studentId: 's1', status: 'completed'));
        final result = (await repository.getPending('s1')).data!;
        expect(result.length, 2);
        expect(result.first.id, 'a2');
      });

      test('returns empty when no pending actions', () async {
        await repository.create(createTestAction(
          id: 'a1', studentId: 's1', status: 'completed'));
        expect((await repository.getPending('s1')).data, isEmpty);
      });

      test('returns empty for student with no actions', () async {
        expect((await repository.getPending('none')).data, isEmpty);
      });
    });

    group('markCompleted', () {
      test('completes a claimed (executing) action', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        await repository.markExecuting('a1');
        final result = await repository.markCompleted('a1');
        expect(result.isSuccess, isTrue);
        final stored = await repository.get('a1');
        expect(stored.data?.status, 'completed');
      });

      test('refuses a pending action and leaves it pending', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        final result = await repository.markCompleted('a1');
        expect(result.isFailure, isTrue);
        expect((await repository.get('a1')).data?.status, 'pending');
      });

      test('returns failure for non-existent action and leaves others untouched', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));

        final result = await repository.markCompleted('none');

        expect(result.isFailure, isTrue);
        // The unrelated action keeps its status.
        expect((await repository.get('a1')).data?.status, 'pending');
      });
    });

    group('markRejected', () {
      test('marks pending action as rejected', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        final result = await repository.markRejected('a1');
        expect(result.isSuccess, isTrue);
        final stored = await repository.get('a1');
        expect(stored.data?.status, 'rejected');
      });

      test('refuses an executing action and leaves it executing', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        await repository.markExecuting('a1');
        final result = await repository.markRejected('a1');
        expect(result.isFailure, isTrue);
        expect((await repository.get('a1')).data?.status, 'executing',
            reason: 'a dismiss during execution must never overwrite the '
                'in-flight status');
      });

      test('returns failure for non-existent action', () async {
        final result = await repository.markRejected('none');
        expect(result.isFailure, isTrue);
      });
    });

    group('markExecuting/markPending', () {
      test('claims a pending action as executing', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        final result = await repository.markExecuting('a1');
        expect(result.isSuccess, isTrue);
        expect((await repository.get('a1')).data?.status, 'executing');
        // Claimed actions are no longer pending.
        expect((await repository.getPending('s1')).data, isEmpty);
      });

      test('second claim fails and does not change status', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        await repository.markExecuting('a1');
        final second = await repository.markExecuting('a1');
        expect(second.isFailure, isTrue);
        expect((await repository.get('a1')).data?.status, 'executing');
      });

      test('completed action cannot be claimed again', () async {
        await repository.create(
            createTestAction(id: 'a1', studentId: 's1', status: 'completed'));
        final result = await repository.markExecuting('a1');
        expect(result.isFailure, isTrue);
        expect((await repository.get('a1')).data?.status, 'completed');
      });

      test('rejected action cannot be claimed', () async {
        await repository.create(
            createTestAction(id: 'a1', studentId: 's1', status: 'rejected'));
        final result = await repository.markExecuting('a1');
        expect(result.isFailure, isTrue);
        expect((await repository.get('a1')).data?.status, 'rejected');
      });

      test('missing action cannot be claimed', () async {
        final result = await repository.markExecuting('none');
        expect(result.isFailure, isTrue);
      });

      test('markPending reverts an executing action to pending', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        await repository.markExecuting('a1');
        final result = await repository.markPending('a1');
        expect(result.isSuccess, isTrue);
        expect((await repository.get('a1')).data?.status, 'pending');
      });

      test('markPending fails for a non-executing action', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        final result = await repository.markPending('a1');
        expect(result.isFailure, isTrue);
        expect((await repository.get('a1')).data?.status, 'pending');
      });
    });

    group('markExecutedUnconfirmed', () {
      test('moves an executing action to the terminal state', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        await repository.markExecuting('a1');
        final result = await repository.markExecutedUnconfirmed('a1');
        expect(result.isSuccess, isTrue);
        expect(
            (await repository.get('a1')).data?.status, 'executed-unconfirmed');
        expect((await repository.getPending('s1')).data, isEmpty);
      });

      test('is terminal: cannot be claimed or reverted to pending', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        await repository.markExecuting('a1');
        await repository.markExecutedUnconfirmed('a1');
        final claim = await repository.markExecuting('a1');
        expect(claim.isFailure, isTrue);
        final revert = await repository.markPending('a1');
        expect(revert.isFailure, isTrue);
        expect(
            (await repository.get('a1')).data?.status, 'executed-unconfirmed');
      });

      test('fails for an action that was never claimed', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        final result = await repository.markExecutedUnconfirmed('a1');
        expect(result.isFailure, isTrue);
        expect((await repository.get('a1')).data?.status, 'pending');
      });
    });

    group('delete', () {
      test('removes an action', () async {
        await repository.create(createTestAction(id: 'a1'));
        await repository.delete('a1');
        expect((await repository.get('a1')).data, isNull);
      });

      test('does nothing for non-existent id', () async {
        await repository.create(createTestAction(id: 'a1'));

        final result = await repository.delete('none');

        expect(result.isSuccess, isTrue);
        expect((await repository.get('none')).data, isNull);
        // The unrelated action must survive the no-op delete.
        expect((await repository.get('a1')).data, isNotNull);
      });
    });

    group('clearAll', () {
      test('removes all actions for a student', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        await repository.create(createTestAction(id: 'a2', studentId: 's1'));
        await repository.create(createTestAction(id: 'a3', studentId: 's2'));
        await repository.clearAll('s1');
        expect((await repository.get('a1')).data, isNull);
        expect((await repository.get('a2')).data, isNull);
        expect((await repository.get('a3')).data, isNotNull);
      });

      test('does nothing when student has no actions', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));

        final result = await repository.clearAll('none');

        expect(result.isSuccess, isTrue);
        // Other students' actions must survive the no-op clear.
        expect((await repository.get('a1')).data, isNotNull);
      });
    });

    group('hasPending', () {
      test('returns true when student has pending actions', () async {
        await repository.create(createTestAction(id: 'a1', studentId: 's1'));
        expect((await repository.hasPending('s1')).data, isTrue);
      });

      test('returns false when no pending actions exist', () async {
        await repository.create(createTestAction(
          id: 'a1', studentId: 's1', status: 'completed'));
        expect((await repository.hasPending('s1')).data, isFalse);
      });

      test('returns false for student with no actions', () async {
        expect((await repository.hasPending('none')).data, isFalse);
      });
    });
  });

  group('error handling', () {
    test('getPending returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.getPending('test');
      expect(result.isFailure, isTrue);
    });

    test('create returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final action = createTestAction();
      final result = await repo.create(action);
      expect(result.isFailure, isTrue);
    });

    test('markCompleted returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.markCompleted('any');
      expect(result.isFailure, isTrue);
    });

    test('markRejected returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.markRejected('any');
      expect(result.isFailure, isTrue);
    });

    test('clearAll returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.clearAll('test');
      expect(result.isFailure, isTrue);
    });

    test('markExecuting returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.markExecuting('any');
      expect(result.isFailure, isTrue);
    });

    test('markPending returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.markPending('any');
      expect(result.isFailure, isTrue);
    });

    test('hasPending returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.hasPending('test');
      expect(result.isFailure, isTrue);
    });

    test('claimPendingAction returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.claimPendingAction('any');
      expect(result.isFailure, isTrue);
    });

    test('releaseClaim returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.releaseClaim('any');
      expect(result.isFailure, isTrue);
    });

    test('claimPendingAction returns failure when the write fails', () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.claimPendingAction('a1');
      expect(result.isFailure, isTrue);
    });

    test('releaseClaim returns failure when the write fails', () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1', status: 'executing'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.releaseClaim('a1');
      expect(result.isFailure, isTrue);
    });

    test('resetStaleExecutingActions returns failure when box throws', () async {
      final repo = PendingActionRepository();
      repo.attachBox(_ThrowingPendingActionBox());
      final result = await repo.resetStaleExecutingActions();
      expect(result.isFailure, isTrue);
    });
  });

  group('write failure propagation', () {
    test('markCompleted returns failure when the write fails', () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1', status: 'executing'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.markCompleted('a1');
      expect(result.isFailure, isTrue);
    });

    test('markRejected returns failure when the write fails', () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.markRejected('a1');
      expect(result.isFailure, isTrue);
    });

    test('clearAll returns failure when a delete fails', () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.clearAll('s1');
      expect(result.isFailure, isTrue);
    });

    test('clearAll restores records when the bulk delete fails midway',
        () async {
      final box = _PartiallyFailingPendingActionBox()
        ..seed(createTestAction(id: 'a1', studentId: 's1'))
        ..seed(createTestAction(id: 'a2', studentId: 's1'));
      final repo = PendingActionRepository();
      repo.attachBox(box);

      final result = await repo.clearAll('s1');

      expect(result.isFailure, isTrue);
      expect(
        box.keysInStorage,
        containsAll(<String>['a1', 'a2']),
        reason: 'a mid-way delete failure must not leave a partial clear',
      );
    });

    test('clearAll flushes the box before reporting success', () async {
      final box = _PartiallyFailingPendingActionBox(failDeleteAll: false)
        ..seed(createTestAction(id: 'a1', studentId: 's1'));
      final repo = PendingActionRepository();
      repo.attachBox(box);

      final result = await repo.clearAll('s1');

      expect(result.isSuccess, isTrue);
      expect(box.flushCount, 1);
    });

    test('markExecuting returns failure when the write fails', () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.markExecuting('a1');
      expect(result.isFailure, isTrue);
    });

    test('markCompleted returns failure when box is not open', () async {
      final repo = PendingActionRepository();
      final result = await repo.markCompleted('a1');
      expect(result.isFailure, isTrue);
    });

    test('resetStaleExecutingActions returns failure when a reset write fails',
        () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1', status: 'executing'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.resetStaleExecutingActions();
      expect(result.isFailure, isTrue);
    });

    test('init returns failure when opening the box fails', () async {
      final repo = _FailingOpenPendingActionRepository();
      final result = await repo.init();
      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated open failure'));
    });

    test('resetStaleExecutingActions succeeds when nothing is stale', () async {
      final box = _WriteFailingPendingActionBox();
      box.seed(createTestAction(id: 'a1', studentId: 's1'));
      final repo = PendingActionRepository();
      repo.attachBox(box);
      final result = await repo.resetStaleExecutingActions();
      expect(result.isSuccess, isTrue);
    });
  });

  group('PendingActionRepository (init with real Hive)', () {
    late PendingActionRepository repository;
    late String hivePath;

    setUpAll(() {
      Hive.registerAdapter(_TestPendingActionAdapter());
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('pa_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      PendingActionRepository.clearInProcessClaims();
      repository = PendingActionRepository();
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('pending_actions');
    });

    test('init opens box and supports CRUD', () async {
      final action = createTestAction(id: 'hive-1');
      await repository.create(action);
      final stored = await repository.get('hive-1');
      expect(stored.data, isNotNull);
      expect(stored.data!.actionType, 'schedule');
    });

    test('getPending works after init', () async {
      await repository.create(createTestAction(id: 'a1', studentId: 's1'));
      await repository.create(createTestAction(id: 'a2', studentId: 's1', status: 'completed'));
      expect((await repository.getPending('s1')).data, hasLength(1));
    });

    test('markCompleted works after init', () async {
      await repository.create(createTestAction(id: 'm1', studentId: 's1'));
      await repository.markExecuting('m1');
      await repository.markCompleted('m1');
      final stored = await repository.get('m1');
      expect(stored.data?.status, 'completed');
    });

    test('markRejected works after init', () async {
      await repository.create(createTestAction(id: 'rj1', studentId: 's1'));
      await repository.markRejected('rj1');
      final stored = await repository.get('rj1');
      expect(stored.data?.status, 'rejected');
    });

    test('clearAll removes all actions for a student', () async {
      await repository.create(createTestAction(id: 'ca1', studentId: 's1'));
      await repository.create(createTestAction(id: 'ca2', studentId: 's1'));
      await repository.create(createTestAction(id: 'ca3', studentId: 's2'));
      await repository.clearAll('s1');
      expect((await repository.get('ca1')).data, isNull);
      expect((await repository.get('ca2')).data, isNull);
      expect((await repository.get('ca3')).data, isNotNull);
    });

    test('markExecuting claims once and markPending reverts (Hive)', () async {
      await repository.create(createTestAction(id: 'c1', studentId: 's1'));
      expect((await repository.markExecuting('c1')).isSuccess, isTrue);
      expect((await repository.get('c1')).data?.status, 'executing');
      expect((await repository.markExecuting('c1')).isFailure, isTrue);
      expect((await repository.markPending('c1')).isSuccess, isTrue);
      expect((await repository.get('c1')).data?.status, 'pending');
    });

    test('only the legal transitions are accepted (full table)', () async {
      const statuses = [
        'pending',
        'executing',
        'completed',
        'rejected',
        'executed-unconfirmed',
      ];
      const allowed = {
        'pending->executing',
        'pending->rejected',
        'executing->pending',
        'executing->completed',
        'executing->executed-unconfirmed',
        'executed-unconfirmed->rejected',
      };
      Future<Result<void>> transition(String id, String to) {
        switch (to) {
          case 'executing':
            return repository.markExecuting(id);
          case 'pending':
            return repository.markPending(id);
          case 'rejected':
            return repository.markRejected(id);
          case 'completed':
            return repository.markCompleted(id);
          case 'executed-unconfirmed':
            return repository.markExecutedUnconfirmed(id);
        }
        throw ArgumentError.value(to);
      }

      for (final from in statuses) {
        for (final to in statuses) {
          final id = '$from-to-$to';
          await repository.create(
              createTestAction(id: id, studentId: 's1', status: from));
          final result = await transition(id, to);
          final legal = allowed.contains('$from->$to');
          expect(result.isSuccess, legal, reason: '$from -> $to');
          expect((await repository.get(id)).data?.status,
              legal ? to : from,
              reason: '$from -> $to');
        }
      }
    });

    test('hasPending returns true when pending actions exist', () async {
      await repository.create(createTestAction(id: 'hp1', studentId: 's1'));
      expect((await repository.hasPending('s1')).data, isTrue);
    });

    test('hasPending returns false when only completed actions exist', () async {
      await repository.create(createTestAction(id: 'hp2', studentId: 's1', status: 'completed'));
      expect((await repository.hasPending('s1')).data, isFalse);
    });

    test('claimPendingAction claims a pending action once', () async {
      await repository.create(createTestAction(id: 'c1', studentId: 's1'));
      expect((await repository.claimPendingAction('c1')).data, isTrue);
      expect((await repository.get('c1')).data?.status, 'executing');
      expect((await repository.claimPendingAction('c1')).data, isFalse);
    });

    test('claimPendingAction returns false for missing action', () async {
      expect((await repository.claimPendingAction('missing')).data, isFalse);
    });

    test('releaseClaim returns a claimed action to pending', () async {
      await repository.create(createTestAction(id: 'c2', studentId: 's1'));
      await repository.claimPendingAction('c2');
      await repository.releaseClaim('c2');
      expect((await repository.get('c2')).data?.status, 'pending');
      expect((await repository.claimPendingAction('c2')).data, isTrue);
    });

    test('releaseClaim is a no-op for non-claimed actions', () async {
      await repository.create(createTestAction(id: 'c3', studentId: 's1'));
      await repository.releaseClaim('c3');
      expect((await repository.get('c3')).data?.status, 'pending');
      await repository.releaseClaim('missing');
    });

    test('init resets a stale executing action to pending (crash recovery)',
        () async {
      await repository.create(
          createTestAction(id: 'stuck-1', studentId: 's1', status: 'executing'));
      expect((await repository.getPending('s1')).data, isEmpty);
      // Simulate a restart: opening the box again sweeps stale claims.
      final restart = await repository.init();
      expect(restart.isSuccess, isTrue);
      final pending = await repository.getPending('s1');
      expect(pending.isSuccess, isTrue);
      expect(pending.data!.map((a) => a.id), contains('stuck-1'));
    });

    test('init does not reset a claim held by this process', () async {
      await repository.create(createTestAction(id: 'live-1', studentId: 's1'));
      expect((await repository.markExecuting('live-1')).isSuccess, isTrue);
      // Every planner load, accept and dismiss calls init(); a concurrent
      // init must not resurrect the in-flight claim as retryable.
      final concurrent = await repository.init();
      expect(concurrent.isSuccess, isTrue);
      expect((await repository.get('live-1')).data?.status, 'executing');
      expect((await repository.getPending('s1')).data, isEmpty);
      expect((await repository.markPending('live-1')).isSuccess, isTrue);
    });

    test('resetStaleExecutingActions leaves completed rows untouched', () async {
      await repository.create(
          createTestAction(id: 'done-1', studentId: 's1', status: 'completed'));
      final result = await repository.resetStaleExecutingActions();
      expect(result.isSuccess, isTrue);
      expect((await repository.get('done-1')).data?.status, 'completed');
      expect((await repository.getPending('s1')).data, isEmpty);
    });
  });
}

class _FailingOpenPendingActionRepository extends PendingActionRepository {
  @override
  Future<void> openBox(String boxName) async =>
      throw Exception('simulated open failure');
}

class _ThrowingPendingActionBox implements Box<PendingActionModel> {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw Exception('Simulated Hive error');
  }
}

/// A box whose reads succeed but whose writes fail, to verify that
/// [PendingActionRepository] propagates write [Result]s instead of
/// masking them as success.
class _WriteFailingPendingActionBox implements Box<PendingActionModel> {
  final Map<String, PendingActionModel> _storage = {};

  void seed(PendingActionModel action) => _storage[action.id] = action;

  @override
  bool get isOpen => true;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw Exception('Unexpected box call: ${invocation.memberName}');
  }

  @override
  PendingActionModel? get(dynamic key, {dynamic defaultValue}) =>
      _storage[key as String?];

  @override
  Future<void> put(dynamic key, PendingActionModel value) async {
    throw Exception('Simulated write failure');
  }

  @override
  Future<void> delete(dynamic key) async {
    throw Exception('Simulated delete failure');
  }

  @override
  Iterable<PendingActionModel> get values => _storage.values;
}

/// In-memory box whose [deleteAll] removes one record and then fails, to
/// verify that `clearAll` rolls back a partial clear instead of leaving the
/// box half-empty. With [failDeleteAll] false it behaves like a healthy box
/// and counts flushes.
class _PartiallyFailingPendingActionBox implements Box<PendingActionModel> {
  _PartiallyFailingPendingActionBox({this.failDeleteAll = true});

  final bool failDeleteAll;
  final Map<String, PendingActionModel> _storage = {};
  int flushCount = 0;

  Iterable<String> get keysInStorage => _storage.keys;

  @override
  bool get isOpen => true;

  void seed(PendingActionModel action) => _storage[action.id] = action;

  @override
  Iterable<PendingActionModel> get values => _storage.values;

  @override
  PendingActionModel? get(dynamic key, {PendingActionModel? defaultValue}) =>
      _storage[key.toString()] ?? defaultValue;

  @override
  Future<void> put(dynamic key, PendingActionModel value) async {
    _storage[key.toString()] = value;
  }

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    for (final key in keys) {
      _storage.remove(key.toString());
      if (failDeleteAll) {
        throw Exception('Simulated mid-way delete failure');
      }
    }
  }

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key.toString());

  @override
  Future<void> flush() async => flushCount++;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw Exception('Unexpected box call: ${invocation.memberName}');
}

class _TestPendingActionAdapter extends TypeAdapter<PendingActionModel> {
  @override
  final int typeId = 5;

  @override
  PendingActionModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PendingActionModel(
      id: fields[0] as String,
      studentId: fields[1] as String,
      actionType: fields[2] as String,
      topicTitle: fields[3] as String? ?? '',
      sessionId: fields[4] as String?,
      payload: (fields[5] as Map?)?.map((k, v) => MapEntry(k as String, v)) ?? {},
      createdAt: fields[6] as DateTime,
      status: fields[7] as String? ?? 'pending',
    );
  }

  @override
  void write(BinaryWriter writer, PendingActionModel obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.studentId)
      ..writeByte(2)
      ..write(obj.actionType)
      ..writeByte(3)
      ..write(obj.topicTitle)
      ..writeByte(4)
      ..write(obj.sessionId)
      ..writeByte(5)
      ..write(obj.payload)
      ..writeByte(6)
      ..write(obj.createdAt)
      ..writeByte(7)
      ..write(obj.status);
  }
}
