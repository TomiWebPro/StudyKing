import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';

class PendingActionRepository extends Repository<PendingActionModel> {
  static final Logger _logger = const Logger('PendingActionRepository');
  PendingActionRepository() : super(boxName: HiveBoxNames.pendingActions);

  /// Ids claimed by this process through [markExecuting] and not yet
  /// released. The crash-recovery sweep must never reset these: a row left
  /// `executing` after a failed completion is deliberately non-pending so it
  /// cannot be executed again, and a concurrent `init()` (every planner load,
  /// accept or dismiss) must not resurrect an in-flight accept. A process
  /// restart starts with an empty set, which is exactly when rows left by the
  /// dead process should become retryable again.
  static final Set<String> _claimsInProcess = {};

  /// Clears the in-process claim registry. Test-only: production code never
  /// needs it because a real restart starts from an empty set.
  @visibleForTesting
  static void clearInProcessClaims() => _claimsInProcess.clear();

  Future<Result<void>> init() async {
    final openResult = await openBox(HiveBoxNames.pendingActions);
    if (openResult.isFailure) return openResult;
    return resetStaleExecutingActions();
  }

  /// Crash recovery: rows left in `executing` by a process that died between
  /// claim and completion are reset to `pending` so they surface as retryable
  /// again instead of being stranded outside [getPending] forever.
  ///
  /// Claims held by this process are skipped - see [_claimsInProcess].
  Future<Result<void>> resetStaleExecutingActions() async {
    try {
      final stale = filterBy((a) => a.status, 'executing').toList();
      for (final action in stale) {
        if (_claimsInProcess.contains(action.id)) continue;
        final pending = action.copyWith(status: 'pending');
        final result = await super.save(action.id, pending);
        if (result.isFailure) {
          _logger.w('Failed to reset stale executing action ${action.id}',
              result.error);
          return result;
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to reset stale executing actions', e);
      return Result.failure(e.toString());
    }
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

  /// Actions of [studentId] that ran without their result being confirmed.
  ///
  /// Kept apart from [getPending]: these must be checked and dismissed, never
  /// accepted a second time (#4096).
  Future<Result<List<PendingActionModel>>> getNeedsReview(
    String studentId,
  ) async {
    return Result.capture(() async {
      final byStudent = filterBy((a) => a.studentId, studentId);
      return byStudent
          .where((a) => a.status == 'executed-unconfirmed')
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }, context: 'PendingActionRepository.getNeedsReview');
  }

  /// The only legal status transitions of a pending action. Every status
  /// mutation goes through [_transitionStatus], which refuses anything not
  /// listed here, so a stale tap (dismiss during execution, double accept,
  /// late completion write) can never overwrite a newer status.
  ///
  /// - `pending` -> `executing` (claim) or `rejected` (dismiss)
  /// - `executing` -> `pending` (revert a failed attempt), `completed`, or
  ///   `executed-unconfirmed` (side effects happened, completion write failed)
  /// - `executed-unconfirmed` -> `rejected` (manual resolution after review)
  ///
  /// `completed` and `rejected` are terminal.
  static const Map<String, Set<String>> _legalTransitions = {
    'pending': {'executing', 'rejected'},
    'executing': {'pending', 'completed', 'executed-unconfirmed'},
    'executed-unconfirmed': {'rejected'},
  };

  /// Marks a claimed (`executing`) action as `completed` after its side
  /// effect succeeded. Refused for any other status.
  Future<Result<void>> markCompleted(String id) =>
      _transitionStatus(id, toStatus: 'completed');

  /// Atomically claims a still-pending action for execution by moving
  /// it to `executing` before any side effect runs. Fails (and writes
  /// nothing) when the action is missing or no longer pending, so a
  /// double tap / second accept can never execute it twice.
  Future<Result<void>> markExecuting(String id) async {
    // Reserve before writing: Hive shows `executing` while the write is still
    // in flight, and a concurrent init() must not reset it (#4238). Only the
    // caller that made the reservation may take it back.
    final reserved = _claimsInProcess.add(id);
    final result = await _transitionStatus(id, toStatus: 'executing');
    if (result.isFailure && reserved) _claimsInProcess.remove(id);
    return result;
  }

  /// Reverts a claimed `executing` action back to `pending` after a
  /// failed (not-yet-executed) attempt so the user can retry it.
  Future<Result<void>> markPending(String id) =>
      _transitionStatus(id, toStatus: 'pending');

  /// Marks a still-pending action as `rejected` (dismiss). Refused for an
  /// `executing` action: a dismiss must never overwrite an in-flight
  /// execution's status.
  Future<Result<void>> markRejected(String id) =>
      _transitionStatus(id, toStatus: 'rejected');

  /// Terminal state for an action whose side effects already happened
  /// but whose completion write failed.
  ///
  /// Never revert such an action to `pending` (nor release its claim):
  /// a retry would execute it a second time. `executed-unconfirmed` is
  /// not claimable by any accept path, and it must be resolved manually
  /// (e.g. dismissed as rejected after checking the booked lesson).
  Future<Result<void>> markExecutedUnconfirmed(String id) =>
      _transitionStatus(id, toStatus: 'executed-unconfirmed');

  Future<Result<void>> _transitionStatus(
    String id, {
    required String toStatus,
  }) async {
    try {
      final action = box.get(id);
      if (action == null) {
        _claimsInProcess.remove(id);
        _logger.w('Pending action $id not found for status $toStatus');
        return Result.failure('Pending action $id not found');
      }
      final allowed = _legalTransitions[action.status] ?? const <String>{};
      if (!allowed.contains(toStatus)) {
        _logger.w(
            'Pending action $id is ${action.status} and cannot become $toStatus');
        return Result.failure(
            'Pending action $id cannot go from ${action.status} to $toStatus');
      }
      final result =
          await super.save(id, action.copyWith(status: toStatus));
      if (result.isFailure) {
        _logger.w(
            'Failed to set pending action $id to $toStatus', result.error);
      } else if (toStatus == 'executing') {
        _claimsInProcess.add(id);
      } else {
        _claimsInProcess.remove(id);
      }
      return result;
    } catch (e) {
      _logger.w('Failed to set pending action $id to $toStatus', e);
      return Result.failure(e.toString());
    }
  }

  /// Atomically claims a pending action for execution.
  ///
  /// Only a `pending` action transitions to `executing`; returns
  /// `success(false)` when the action is missing or already handled, so a
  /// second accept of the same action can never re-execute it.
  Future<Result<bool>> claimPendingAction(String id) async {
    var reserved = false;
    try {
      final action = box.get(id);
      if (action == null || action.status != 'pending') {
        return Result.success(false);
      }
      reserved = _claimsInProcess.add(id);
      final result =
          await super.save(id, action.copyWith(status: 'executing'));
      if (result.isFailure) {
        if (reserved) _claimsInProcess.remove(id);
        _logger.w('Failed to claim pending action $id', result.error);
        return Result.failure(result.error);
      }
      return Result.success(true);
    } catch (e) {
      if (reserved) _claimsInProcess.remove(id);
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
