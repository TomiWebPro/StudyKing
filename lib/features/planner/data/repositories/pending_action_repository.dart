import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';

class PendingActionRepository extends Repository<PendingActionModel> {
  static final Logger _logger = const Logger('PendingActionRepository');
  PendingActionRepository() : super(boxName: HiveBoxNames.pendingActions);

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.pendingActions);
    }, context: 'PendingActionRepository.init');
  }

  Future<Result<void>> create(PendingActionModel action) async {
    return super.save(action.id, action);
  }

  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    return Result.capture(() async {
      final byStudent = filterBy((a) => a.studentId, studentId);
      return byStudent.where((a) => a.status == 'pending').toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }, context: 'PendingActionRepository.getPending');
  }

  Future<Result<void>> markCompleted(String id) async {
    try {
      final action = box.get(id);
      if (action == null) return Result.success(null);
      final result = await super.save(id, action.copyWith(status: 'completed'));
      if (result.isFailure) {
        _logger.w('Failed to complete pending action $id', result.error);
      }
      return result;
    } catch (e) {
      _logger.w('Failed to complete pending action $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Atomically claims a still-pending action for execution by moving
  /// it to `executing` before any side effect runs. Fails (and writes
  /// nothing) when the action is missing or no longer pending, so a
  /// double tap / second accept can never execute it twice.
  Future<Result<void>> markExecuting(String id) =>
      _transitionStatus(id, fromStatus: 'pending', toStatus: 'executing');

  /// Reverts a claimed `executing` action back to `pending` after a
  /// failed (not-yet-executed) attempt so the user can retry it.
  Future<Result<void>> markPending(String id) =>
      _transitionStatus(id, fromStatus: 'executing', toStatus: 'pending');

  /// Terminal state for an action whose side effects already happened
  /// but whose completion write failed.
  ///
  /// Never revert such an action to `pending` (nor release its claim):
  /// a retry would execute it a second time. `executed-unconfirmed` is
  /// not claimable by any accept path, and it must be resolved manually
  /// (e.g. dismissed as rejected after checking the booked lesson).
  Future<Result<void>> markExecutedUnconfirmed(String id) => _transitionStatus(
      id, fromStatus: 'executing', toStatus: 'executed-unconfirmed');

  Future<Result<void>> _transitionStatus(
    String id, {
    required String fromStatus,
    required String toStatus,
  }) async {
    try {
      final action = box.get(id);
      if (action == null) {
        _logger.w('Pending action $id not found for status $toStatus');
        return Result.failure('Pending action $id not found');
      }
      if (action.status != fromStatus) {
        _logger.w(
            'Pending action $id is ${action.status}, expected $fromStatus');
        return Result.failure(
            'Pending action $id is not $fromStatus (status: ${action.status})');
      }
      final result =
          await super.save(id, action.copyWith(status: toStatus));
      if (result.isFailure) {
        _logger.w(
            'Failed to set pending action $id to $toStatus', result.error);
      }
      return result;
    } catch (e) {
      _logger.w('Failed to set pending action $id to $toStatus', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> markRejected(String id) async {
    try {
      final action = box.get(id);
      if (action == null) return Result.success(null);
      final result = await super.save(id, action.copyWith(status: 'rejected'));
      if (result.isFailure) {
        _logger.w('Failed to reject pending action $id', result.error);
      }
      return result;
    } catch (e) {
      _logger.w('Failed to reject pending action $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Atomically claims a pending action for execution.
  ///
  /// Only a `pending` action transitions to `executing`; returns
  /// `success(false)` when the action is missing or already handled, so a
  /// second accept of the same action can never re-execute it.
  Future<Result<bool>> claimPendingAction(String id) async {
    try {
      final action = box.get(id);
      if (action == null || action.status != 'pending') {
        return Result.success(false);
      }
      final result =
          await super.save(id, action.copyWith(status: 'executing'));
      if (result.isFailure) {
        _logger.w('Failed to claim pending action $id', result.error);
        return Result.failure(result.error);
      }
      return Result.success(true);
    } catch (e) {
      _logger.w('Failed to claim pending action $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Releases a previously claimed action back to `pending` so a failed
  /// execution can be retried. No-op unless the action is `executing`.
  ///
  /// Only for failures that happened BEFORE any side effect. Once the
  /// action has executed, never release its claim: use
  /// [markExecutedUnconfirmed] instead, otherwise a retry would execute
  /// it a second time.
  Future<Result<void>> releaseClaim(String id) async {
    try {
      final action = box.get(id);
      if (action == null || action.status != 'executing') {
        return Result.success(null);
      }
      final result =
          await super.save(id, action.copyWith(status: 'pending'));
      if (result.isFailure) {
        _logger.w('Failed to release claim on pending action $id', result.error);
      }
      return result;
    } catch (e) {
      _logger.w('Failed to release claim on pending action $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> clearAll(String studentId) async {
    try {
      final actions = filterBy((a) => a.studentId, studentId);
      if (actions.isEmpty) return Result.success(null);
      final snapshot = <String, PendingActionModel>{
        for (final action in actions) action.id: action,
      };
      try {
        // One bulk write: Hive applies deleteAll as a single keystore
        // transaction, so it either lands or it does not.
        await box.deleteAll(snapshot.keys);
        await box.flush();
        return Result.success(null);
      } catch (e) {
        _logger.w('Bulk clear failed; restoring removed actions', e);
        // Roll back whatever the failed bulk delete removed so the caller
        // never sees a half-cleared box.
        for (final entry in snapshot.entries) {
          if (!box.containsKey(entry.key)) {
            await box.put(entry.key, entry.value);
          }
        }
        await box.flush();
        return Result.failure('Failed to clear pending actions: $e');
      }
    } catch (e) {
      _logger.w('Failed to clear pending actions for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> hasPending(String studentId) async {
    return Result.capture(() async {
      final byStudent = filterBy((a) => a.studentId, studentId);
      return byStudent.any((a) => a.status == 'pending');
    }, context: 'PendingActionRepository.hasPending');
  }
}
