# PendingActionRepository discards inner write Results — pending-action updates fail silently as success

Status: claimed by opencode-agent at 2026-10-13T17:15:19Z
## Severity
Medium — `markCompleted`, `markRejected`, and `clearAll` await `super.save`/`super.delete` inside `Result.capture` closures and discard the returned `Future<Result<void>>`. `Repository.save`/`delete` catch internally and return `Result.failure` (never throw), so all three methods return `Result.success(null)` even when the Hive write failed, and the planner service reports accepted/dismissed actions that were never updated.

## Affected area
Planner data — `lib/features/planner/data/repositories/pending_action_repository.dart` (`markCompleted` line 27-34, `markRejected` line 36-43, `clearAll` line 45-52); callers `lib/features/planner/services/planner_service.dart:690` (`acceptPendingAction`) and `:702` (`dismissPendingAction`).

## Description
```dart
Future<Result<void>> markCompleted(String id) async {
  return Result.capture(() async {
    final action = box.get(id);
    if (action != null) {
      await super.save(id, action.copyWith(status: 'completed'));  // line 31 — discarded
    }
  }, context: 'PendingActionRepository.markCompleted');
}
```
`Result.capture` only converts thrown exceptions; `super.save` returns `Result.failure` instead of throwing, so the failure is swallowed. Consequently:

- `planner_service.dart:690` — `acceptPendingAction` does `await pendingActionRepo.markCompleted(actionId);` (result discarded) then `return Result.success(executed);` — the action stays `pending` in Hive while the caller is told it completed.
- `planner_service.dart:702` — `dismissPendingAction` does `await pendingActionRepo.markRejected(actionId);` (result discarded) then `return Result.success(true);` unconditionally.

Note `PendingActionRepository.create` (line 15-17) already uses the correct pattern (`return super.save(action.id, action);`) — the fix is to make the three mutators consistent with it.

## Steps to reproduce
1. Make the `pending_actions` Hive box unwritable.
2. Accept or dismiss a mentor pending action (e.g. a reschedule request).
3. Observe: the API returns success, but the action remains `pending` and reappears in `getPending` on the next load.

**Expected vs Actual**

- **Expected:** `markCompleted`/`markRejected`/`clearAll` propagate the write `Result`; `acceptPendingAction`/`dismissPendingAction` return the failure.
- **Actual:** write failures are masked as success; pending actions silently stay pending.

## Code analysis
- `lib/features/planner/data/repositories/pending_action_repository.dart:31,40,49` — inner `super.save`/`super.delete` Results discarded.
- `lib/core/data/repository.dart:63-75,97-105` — base write methods return `Result.failure` without throwing.
- `lib/features/planner/services/planner_service.dart:690,702` — callers discard the repository results.

## Suggested approach
Propagate the inner result (same pattern as `PendingActionRepository.create`):

```dart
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
```
And in `planner_service.dart`, return the propagated result instead of unconditional success.
