# LongTermMemory.addActionItem returns Future<void> and discards create()'s Result — pending-action write failures are silent
Status: claimed by issue-fixer at 2026-10-11T18:14:39Z

## Severity
Low-medium — a public `LongTermMemory` service method violates the `Result<T>` convention and silently drops a failed pending-action write. Currently only exercised by tests (no production caller yet), so it is a latent trap for the first production wiring; once wired, a failed write will be indistinguishable from success.

## Affected area
Core services / Mentor long-term memory — `lib/core/services/long_term_memory.dart` (`addActionItem`); dependency `lib/features/planner/data/repositories/pending_action_repository.dart:15` (`create`).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* `addActionItem` (lines 130-143) is a **public** method but returns `Future<void>` and awaits `_pendingActionRepo.create(action)` at line 142 **discarding the `Future<Result<void>>`**:

```dart
Future<void> addActionItem(String studentId, String actionType,
    {String topicTitle = '', String? sessionId,
     Map<String, dynamic> payload = const {}}) async {
  final action = PendingActionModel(...);
  await _pendingActionRepo.create(action);   // line 142 — Result discarded
}                                            // returns void, no failure path
```

`PendingActionRepository.create` returns `Future<Result<void>>` (`pending_action_repository.dart:15-17` → `super.save` → `Repository.put` at `lib/core/data/repository.dart:67-75`), which catches every exception internally and returns `Result.failure` — it **never throws**. So a failed Hive write (box not open / disk full / corrupted box) is silently dropped: `addActionItem` returns normally and any future caller cannot detect that the pending action was never persisted.

This is the write-method counterpart of the closed `services-mask-failed-result-as-success.md` issue, which flagged only `getPendingActionItems` (`long_term_memory.dart:148`, `result.data ?? []`) — `addActionItem` (a write) was not in its scope.

## Steps to reproduce
1. Make the `pendingActions` Hive box unwritable (box closed/corrupted, or disk full) so `Repository.put` returns `Result.failure`.
2. Call `ltm.addActionItem(studentId, 'review')`.
3. Observe: the call returns normally (no error, no `Result`), but no `PendingActionModel` row exists in the box.

**Expected vs Actual**

- **Expected:** `Future<Result<void>>`; the `create` `Result` is checked, logged with `_logger.w` on failure, and propagated so callers can react.
- **Actual:** `Future<void>`; the `create` `Result` is discarded and write failures are silently dropped.

## Code analysis
- `lib/core/services/long_term_memory.dart:130` — public method declared `Future<void> addActionItem(...)` (not `Result<T>`).
- `lib/core/services/long_term_memory.dart:142` — `await _pendingActionRepo.create(action);` result discarded; no `try`/`catch`, no `Result` return.
- `lib/features/planner/data/repositories/pending_action_repository.dart:15-17` — `create` returns `Future<Result<void>>` (`super.save`).
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.
- `lib/core/services/long_term_memory.dart:10` — `static final Logger _logger = const Logger('LongTermMemory');` already available for the failure log.
- Test coverage that codifies the gap: `test/core/services/long_term_memory_test.dart:162-180` ("addActionItem creates pending action") only asserts the happy path.

## Suggested approach
Change the signature to `Future<Result<void>>` and propagate:
```dart
Future<Result<void>> addActionItem(String studentId, String actionType,
    {String topicTitle = '', String? sessionId,
     Map<String, dynamic> payload = const {}}) async {
  final action = PendingActionModel(...);
  final result = await _pendingActionRepo.create(action);
  if (result.isFailure) {
    _logger.w('Failed to add pending action for $studentId', result.error);
  }
  return result;
}
```
Add a hand-written-fake test whose `create` returns `Result.failure`, asserting `addActionItem` propagates `Result.failure` instead of completing silently.
