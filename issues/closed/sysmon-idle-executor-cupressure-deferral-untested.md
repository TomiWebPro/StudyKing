# IdleExecutor CPU/battery deferral path untested — heavy prep can run under device stress without deferral

Status: claimed by sk-sysmon-test-builder at 2026-10-16T07:26:55Z
## Vision ref

`docs/vision_next_term.md` §4.4 (acceptance criteria):
> "Heavy prep defers under simulated CPU pressure (fake monitor → scheduler
> test), resumes when pressure clears."

`docs/vision_next_term.md` §4.3 (CPU / system monitoring + adequate prep tools):
> "Prep scheduler respects it: heavy jobs yield/defer, light jobs proceed."

## Closeness: FRAGILE

The `SystemMonitorService` abstraction exists (`lib/core/services/system_monitor_service.dart:20-69`)
with `canRunHeavyPrepNow`, and `IdleExecutor` reads it (`lib/core/services/llm_agent/idle_executor.dart:115`)
— but the integration is never exercised by a test. The existing
`idle_executor_test.dart` tests quiet-hours deferral exclusively; none of its
`IdleExecutor` constructors injects a `FakeSystemMonitorService` to verify the
CPU/battery branch fires. `SystemMonitorService` itself is tested in isolation
(`system_monitor_service_test.dart`) but never wired into `IdleExecutor`. The deferral
logic at `idle_executor.dart:115` (`if (next.requiresHeavy && _systemMonitor != null &&
!_systemMonitor!.canRunHeavyPrepNow) { return; }`) has zero coverage, so a regression
that drops the check — or a device reporting stale CPU data — would silently let heavy
prep run under load, with no test failure.

## Severity

Medium — the code path exists but is unverified; a regression could cause heavy
off-period prep (embeddings, question generation) to run on a low-end device
during high CPU / low battery, producing jank, heat, and battery drain. The
`sysmon-service-missing` issue was filed as MISSING against an older codebase;
the service now exists but its integration with `IdleExecutor` lacks a test.

## Affected area

- `lib/core/services/llm_agent/idle_executor.dart:112-120` — CPU/battery deferral branch.
- `test/core/services/llm_agent/idle_executor_test.dart` — no test injects
  `SystemMonitorService` or asserts `requiresHeavy` deferral.
- `test/core/services/system_monitor_service_test.dart` — tests
  `FakeSystemMonitorService.canRunHeavyPrepNow` in isolation; does not test the
  `IdleExecutor` → `SystemMonitorService` handoff.

## Student impact

A student on a 4-year-old phone with battery at 15% opens the app. The
`IdleExecutor` starts heavy LLM tasks (embeddings, question generation)
immediately — even though `SystemMonitorService.canRunHeavyPrepNow` returns false —
because the deferral branch is never asserted by a test. The student experiences
UI jank, heat buildup, and battery drain from background prep that should have
deferred until charging or lower CPU load.

## Steps to reproduce

1. Instantiate `IdleExecutor` with a `FakeSystemMonitorService(canRunHeavyPrepNow: false)`.
2. Enqueue a heavy (`requiresHeavy: true`) task.
3. Call `processNext()`.
4. Observe that no existing test asserts `taskRan == false` — the deferral path
   is unverified. In production, if `canRunHeavyPrepNow` returns false, the task
   is left in the queue; but no automated test guards that contract.

## Expected per vision vs Actual

- **Expected:** A unit test injects `FakeSystemMonitorService(canRunHeavyPrepNow: false)`
  into `IdleExecutor`, enqueues a `requiresHeavy: true` task, calls `processNext()`, and
  asserts the task did **not** run and remains pending. A second test flips the
  monitor to `canRunHeavyPrepNow: true`, calls `processNext()` again, and asserts the
  task runs and `isCompleted == true`. A third test confirms `requiresHeavy: false`
  tasks proceed even when the monitor reports stress (light jobs skip deferral per §4.3).
- **Actual:** `idle_executor_test.dart` only tests quiet-hours deferral (via
  `shouldDeferForQuietHours` callback). No test passes a `SystemMonitorService` to
  `IdleExecutor`, so the CPU/battery guard at `idle_executor.dart:115` is unexercised.

## Code analysis

- `lib/core/services/llm_agent/idle_executor.dart:47-54` — constructor accepts
  `systemMonitor: SystemMonitorService?`.
- `lib/core/services/llm_agent/idle_executor.dart:112-120` — the `requiresHeavy` +
  `canRunHeavyPrepNow` deferral branch. This is the gap: no test constructs an
  `IdleExecutor` with a non-null `systemMonitor` and a low-CPU fake.
- `test/core/services/llm_agent/idle_executor_test.dart` — all `IdleExecutor()`
  constructors omit `systemMonitor`; grep for `FakeSystemMonitorService` → 0 hits
  in this file.
- `test/core/services/system_monitor_service_test.dart:94-119` — `FakeSystemMonitorService`
  is created and `canRunHeavyPrepNow` is read, but never passed to an `IdleExecutor`.

## Solidification criteria

A student on a low-end device with high CPU / low battery has heavy prep tasks
(deferred by `IdleExecutor` consulting `FakeSystemMonitorService.canRunHeavyPrepNow == false`)
held in the queue, not executed. When conditions clear, the same test re-runs
`processNext()` with `canRunHeavyPrepNow == true` and the task completes. Light
tasks proceed regardless. All three scenarios are covered by a unit test in
`idle_executor_test.dart` or `system_monitor_service_test.dart`.
