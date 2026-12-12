# registerCancelCompleter drops task fields when re-creating the task

Status: claimed by ling-fixer at 2026-10-14T03:02:43Z
**Severity:** low (latent logic defect — the method currently has
no production callers; it is exercised only by tests)
**Affected area:** Core services —
`lib/core/services/llm_task_manager.dart`
(`registerCancelCompleter`)
**Reported by:** inline finder pass (sk-finder rules)

## Description

```dart
Completer<void>? registerCancelCompleter(String taskId) {
  ...
  _tasks[idx] = LlmTask(
    id: _tasks[idx].id,
    feature: _tasks[idx].feature,
    modelId: _tasks[idx].modelId,
    status: _tasks[idx].status,
    startTime: _tasks[idx].startTime,
    cancelCompleter: completer,
  );   // lines 210-217
  return completer;
}
```

The task is rebuilt from scratch instead of copied, so `endTime`,
`tokensUsed`, `estimatedCost`, `error` and `description` are
silently reset to their defaults. Every other mutator (`startTask`,
`completeTask`, `failTask`, `cancelTask`) goes through `copyWith`,
which preserves the full record; this is the only one that drops
fields. If it is ever called on a task that already carried usage
data (its documented purpose is to attach a completer to an
*existing* task), that data is wiped — the task-manager portal
would then show 0 tokens / 0 cost and no error for the task.

## Steps to reproduce

1. `createTask(...)`, `completeTask(taskId, tokensUsed: 123, estimatedCost: 0.01)`.
2. `registerCancelCompleter(taskId)`.
3. Inspect `manager.tasks.first`: `tokensUsed == 0`, `estimatedCost == 0.0`.

**Expected:** the completer is attached and all other fields are
preserved (as `copyWith` does).
**Actual:** usage/cost/error/description fields are reset.

## Code analysis

- `lib/core/services/llm_task_manager.dart:206-219` — manual
  reconstruction omits 5 of the 11 persisted fields.
- `lib/core/services/llm_task_manager.dart:64-89` — `copyWith`
  preserves every field, showing the intended mutation semantics.
- `test/core/services/llm_task_manager_test.dart:209-231` — tests
  assert the completer and status, never the preserved fields, so
  the data loss goes undetected.

## Suggested approach

Re-attach via a copy that preserves all fields (extend `copyWith`
with a `cancelCompleter` parameter, or build the `LlmTask` from
the old instance's getters), and add a test asserting
`tokensUsed`/`estimatedCost`/`description` survive registration.
