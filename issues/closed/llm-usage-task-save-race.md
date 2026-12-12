# Race condition: unawaited box.clear() + box.put() in LlmUsageMeter/LlmTaskManager persistence

Status: claimed by sk-fixer-inline at 2026-10-14T07:22:47Z
## Severity
High — silent data loss and flaky test suite (full `flutter test` fails
nondeterministically, ~1 random test per run, occasionally hangs).

## Affected area
- `lib/core/services/llm_usage_meter.dart` (`_saveToBox`, line 79)
- `lib/core/services/llm_task_manager.dart` (`_saveToBox`, line 126)

## Description
Both `_saveToBox()` methods fire `box.clear()` and each `box.put(...)`
without awaiting. Hive's `clear()` is `await backend.clear();
keystore.clear()` and `put()` is `await backend.writeFrames(...);
keystore.insert(...)`, so the two unawaited futures race:

- If the put's `keystore.insert` lands *before* clear's
  `keystore.clear()`, the just-written records are wiped from the
  in-memory keystore (silent data loss; box reads see fewer/no records).
- If clear completes first, records persist — so a later `init()` in
  the same process loads stale records, and tests that expect a fresh
  meter/manager see `Expected: <1> Actual: <2>`.

Observed in the full suite (same code, different runs):
- Run A: `llm_service_test.dart: LlmService streaming usage meter for
  all providers OpenAI streaming records usage` — `Expected: <1>
  Actual: <2>` on `usageMeter.getRecords().length`.
- Run B: `llm_service_test.dart: LlmService streaming task manager
  integration marks task as failed on stream error` — `Expected: <1>
  Actual: <2>` on `taskManager.tasks.length`.
- Run C: suite passed; another run hung past 300s.

Isolated/small runs pass because the racy clear usually wins and wipes
the box between tests; under full-suite load the put sometimes wins.

## Steps to reproduce
1. Run the full suite several times: `flutter test`.
2. Observe different single tests failing (or a hang) across runs, all
   with `Expected: <1> Actual: <2>` on meter/task counts.

Minimal repro of the data-loss direction (two tests, first writes a
record via `LlmUsageMeter.recordUsage`, second re-opens the meter and
loads 0 records despite the first test's box showing 1 value).

## Expected vs Actual
Expected: persistence is deterministic — after a mutation the box holds
exactly the current records/tasks, and `init()` loads exactly what was
last persisted.
Actual: writes are nondeterministic; records can be silently dropped or
stale records resurrected on the next `init()`.

## Code analysis
- `lib/core/services/llm_usage_meter.dart:79-86` — `_saveToBox()`
  calls `box.clear()` (line 82) and `box.put(record.id, ...)` (line 84)
  with no awaits; `recordUsage` (line 114) calls it fire-and-forget.
- `lib/core/services/llm_task_manager.dart:126-133` — identical
  pattern: `box.clear()` (line 129), `box.put(task.id, ...)` (line 131),
  called fire-and-forget from `createTask`/`startTask`/`completeTask`/
  `failTask`/`cancelTask`.
- Hive `clear()` (`hive-2.2.3/lib/src/box/box_base_impl.dart:137-142`)
  awaits `backend.clear()` then runs `keystore.clear()`; `putAll`
  (`hive-2.2.3/lib/src/box/lazy_box_impl.dart:48-71`) awaits
  `backend.writeFrames` then runs `keystore.insert`. Interleaving the two
  async continuations is what corrupts state.

## Suggested approach
Make `_saveToBox()` async, `await box.clear()` before the puts, wrap in
try/catch with a `static final Logger` (`.w()` — expected error path),
and serialize saves through a chained trailing future so overlapping
mutations cannot interleave their writes. Then make the two test files
that rely on the racy wipe for isolation deterministic by clearing the
`llm_usage_records` / `llm_tasks` boxes in a `setUp`
(`test/core/services/llm_service_test.dart`,
`test/core/services/llm/llm_chat_service_test.dart`); the meter/task
test files (`llm_usage_meter_test.dart`, `llm_task_manager_test.dart`,
`llm_task_service_test.dart`) already clear boxes in `setUp`.
