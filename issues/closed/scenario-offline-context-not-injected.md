# Mentor/agent context does not inject offline, battery, or CPU status — LLM cannot advise on device-readiness

Status: claimed by vision-solidifier at 2026-10-16T14:50:18Z
## Vision ref

`docs/vision_next_term.md` §4.3:
> "New `SystemMonitorService` (or extend instrumentation): CPU, memory, battery/charging,
> network type; exposes `canRunHeavyPrepNow()`."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects."

Dry-run-test scenario `scenario_api_key_missing.md` Steps 5–6 (FAIL):
> "Heavy prep tasks should defer until conditions improve." / "App should NOT crash or
> show a blank screen."

## Closeness: MISSING

No `SystemMonitorService` exists anywhere in the codebase. A grep for
`SystemMonitor|canRunHeavyPrepNow|battery|Battery` across all of `lib/` returns **zero
matches**. Therefore:
- The mentor LLM cannot know the device is offline, on low battery, or under high CPU load.
- The `IdleExecutor` (`idle_executor.dart:26-109`) enqueues background tasks without any
  CPU/battery awareness — it runs tasks as soon as the queue is non-empty.
- The mentor cannot proactively say "I see you're offline — I'll switch to local Ollama"
  or "Your battery is low, I'll pause heavy prep."

## Severity

Major — prevents CPU-aware prep scheduling and offline-aware agent guidance.

## Affected area

`lib/core/services/llm_agent/mentor_context_builder.dart` — no system-status injection.
`lib/core/services/llm_agent/idle_executor.dart` — no CPU/battery gating.
No `SystemMonitorService` exists in `lib/core/services/`.

## Student impact

A student on a low-end phone with 15% battery and poor network opens the mentor and asks
"Generate practice questions." The agent has no awareness of the device's constrained
state and proceeds to enqueue heavy LLM tasks, draining the battery and failing on the
poor connection — without informing the student or deferring.

## Steps to reproduce

1. Student is on a low-end device, 15% battery, no network.
2. In mentor chat, request: "Generate 50 practice questions."
3. Observe: the `IdleExecutor` immediately starts processing; no check for battery level,
   network type, or CPU load is performed.

## Expected per vision vs Actual

- **Expected:** A `SystemMonitorService` exposes `canRunHeavyPrepNow()` (returns false when
  CPU > 80% or battery saver on). The mentor context injects offline/battery/CPU status.
  Heavy prep tasks defer; light tasks proceed; decisions logged at `d`/`w`.
- **Actual:** No `SystemMonitorService` exists. `IdleExecutor._tryExecuteNext()`
  (`idle_executor.dart:60-87`) executes tasks immediately without system-state checks.
  `MentorContextBuilder` injects no device awareness.

## Code analysis

- `lib/features/mentor/services/mentor_context_builder.dart:52-220` — no battery/network/CPU
  query in `buildContextPrompt()`.
- `lib/core/services/llm_agent/idle_executor.dart:60-87` — `_tryExecuteNext()` runs tasks
  unconditionally; no system-monitor check.
- `lib/core/services/llm_agent/idle_executor.dart:41-44` — `startIdleMonitoring()` only
  polls the task queue on a timer; no device-state polling.
- Grep across `lib/` for `SystemMonitor|canRunHeavyPrepNow|battery` → zero matches.

## Solidification criteria

A `SystemMonitorService` provides CPU%, memory%, battery level + charging status, and
network type. `IdleExecutor` defers heavy tasks when `canRunHeavyPrepNow()` is false. The
mentor context includes a one-line device-status summary so the LLM can proactively advise
the student.
