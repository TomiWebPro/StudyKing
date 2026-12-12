# SystemMonitorService does not exist — no CPU-aware deferral of heavy prep tasks

Status: claimed by sk-vision-agent at 2026-10-16T12:33:31Z (took over from sk-sysmon-agent, stale)
## Vision ref

`docs/vision_next_term.md` §4.3 (CPU / system monitoring + adequate prep tools):
> "New `SystemMonitorService` (or extend instrumentation): CPU, memory, battery/charging,
> network type; exposes `canRunHeavyPrepNow()` (e.g. defer embeddings when CPU >80% or
> battery saver on). Prep scheduler respects it: heavy jobs yield/defer, light jobs
> proceed; all decisions logged at `d`/`w`."

Dry-run-test scenario `scenario_overworked_student.md` Step 5 (FAIL):
> "Heavy prep tasks (embeddings, question generation) should pause."

Dry-run-test scenario `scenario_api_key_missing.md` Step 5 (FAIL):
> "Heavy prep tasks should defer until conditions improve."

## Closeness: MISSING

No `SystemMonitorService` class exists anywhere in `lib/`. A codebase-wide search for
`SystemMonitor|canRunHeavyPrepNow|battery|Battery|cpuUsage|Battery.isBatterySaver` returns
**zero matches**. The `IdleExecutor` (`idle_executor.dart:26-109`) — the closest thing to
a prep scheduler — runs background tasks immediately when the queue is non-empty and has
**no CPU, battery, or network awareness**. It logs at `d` but never defers or yields.

## Severity

Major — without CPU-aware deferral, heavy prep tasks run on low-end devices and poor
networks, causing UI jank, battery drain, and silent failures.

## Affected area

`lib/core/services/` — no `system_monitor_service.dart` exists.
`lib/core/services/llm_agent/idle_executor.dart:60-87` — `_tryExecuteNext()` executes
tasks unconditionally.

## Student impact

A student on a 4-year-old phone with 20% battery opens the app. The `IdleExecutor` starts
heavy LLM tasks (embeddings, question generation) immediately — jank, heat, battery drain
— with no deferral until charging or CPU is idle.

## Steps to reproduce

1. Start StudyKing on a low-end device with battery at 15%.
2. Trigger a background prep task (e.g. lesson block generation via `enqueueBackgroundTask`).
3. Observe: `IdleExecutor._executeTask()` runs the task immediately; no check for
   battery level, battery-saver mode, or CPU load is performed.

## Expected per vision vs Actual

- **Expected:** `SystemMonitorService` samples CPU%, memory%, battery level + charging
  status, and network type. Exposes `canRunHeavyPrepNow()`. `IdleExecutor` consults it:
  heavy jobs defer, light jobs proceed, decisions logged at `d`/`w`.
- **Actual:** No monitoring service exists. `IdleExecutor._tryExecuteNext()`
  (`idle_executor.dart:60-63`) checks only `_isExecuting` and the task queue — device
  state is never considered.

## Code analysis

- Grep across all of `lib/` for `SystemMonitor|canRunHeavyPrepNow|battery` → zero matches.
- `lib/core/services/llm_agent/idle_executor.dart:60-87` — no system-state check before
  executing tasks.
- `lib/core/services/llm_agent/idle_executor.dart:41-44` —
  `startIdleMonitoring()` polls the task queue only, not device state.

## Solidification criteria

A `SystemMonitorService` exists with `canRunHeavyPrepNow()` returning false when battery
< 20% or CPU > 80% or battery-saver is active. `IdleExecutor` defers heavy tasks under
these conditions and logs the decision at `d`. A unit test proves: fake monitor with
high CPU → heavy task is deferred; low CPU → task proceeds.
