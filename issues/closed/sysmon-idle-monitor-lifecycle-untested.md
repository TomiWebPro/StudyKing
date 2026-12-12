# IdleExecutor timer lifecycle (startIdleMonitoring/stopIdleMonitoring) and systemMonitorServiceProvider have no test coverage
Status: claimed by prep-builder at 2026-10-19T23:01:00Z
## Vision ref

`docs/vision_next_term.md` §4.3 — CPU/system monitoring for off-period prep:
> Prep scheduler respects it: heavy jobs yield/defer, light jobs proceed.

`docs/vision_next_term.md` §4.4 acceptance criterion #4:
> No new public API throws; all new services/providers have matching test/** files per AGENTS.md placement (unit vs widget separated, behavioural provider assertions, hand-written fakes).

## Closeness: FRAGILE

The `IdleExecutor` deferral/gate logic is thoroughly unit-tested via
`processNext()` (the synchronous entry point to `_tryExecuteNext`), but the
**production timer lifecycle** that drives automatic retry of deferred tasks is
untested. `AgentFactory.create()` calls `idleExecutor.startIdleMonitoring()` to
spawn a `Timer.periodic` (30 s interval) that polls for deferred tasks, and
`LlmAgent.dispose()` → `IdleExecutor.dispose()` → `stopIdleMonitoring()` is
expected to cancel it. Neither start nor stop of that timer is covered by any
test, so:

- a timer leak on `dispose` (cancel not asserted) could keep polling silently;
- the automatic "resume when pressure clears" behaviour is never exercised;
- `systemMonitorServiceProvider` (which feeds the monitor into `IdleExecutor` via
  `llmAgentProvider`) has no provider-level test in `llm_providers_test.dart`.

## Severity

Medium — correctness of the off-period prep scheduler's production timer path
is unverified; a regression that leaks or fails to fire the timer would stall
all background prep with no test signal.

## Affected area

- `lib/core/services/llm_agent/idle_executor.dart` — `startIdleMonitoring`, `stopIdleMonitoring`
- `lib/core/providers/llm_providers.dart` — `systemMonitorServiceProvider`

## Description

- `IdleExecutor.startIdleMonitoring` (idle_executor.dart:115) creates a
  `Timer.periodic`; `stopIdleMonitoring` (idle_executor.dart:120) cancels it.
  The test suite only exercises `_tryExecuteNext` through the
  `@visibleForTesting processNext()` bypass — the real timer that production
  code relies on is never asserted.
- `llmAgentProvider` (llm_agent_providers.dart:321) builds the agent via
  `AgentFactory.create`, which calls `startIdleMonitoring()`. The test at
  `llm_agent_providers_test.dart:290` creates a real agent but never disposes
  it, leaving the timer running for the remainder of the test process.
- `systemMonitorServiceProvider` (llm_providers.dart:28) is a new provider with
  no entry in `llm_providers_test.dart`. The `IdleExecutor` tests inject fakes
  directly via the constructor, never proving the provider wiring.

## Student impact

If `stopIdleMonitoring` fails to cancel the timer (or `dispose` is skipped),
the background polling loop continues draining a stopped agent. More
concretely, a regression that silently disables `startIdleMonitoring` would
mean deferred heavy prep (embeddings, question variants, lesson pre-generation)
never auto-retries after CPU/battery pressure clears — the student's "prepare
while I'm away" feature would silently stop working with no test catching it.

## Steps to reproduce

1. Run `flutter test test/core/services/llm_agent/idle_executor_test.dart` — no
   test references `startIdleMonitoring` or `stopIdleMonitoring`.
2. Run `flutter test test/core/providers/llm_providers_test.dart` — no test
   references `systemMonitorServiceProvider`.
3. A grep for `startIdleMonitoring` across `test/` returns zero hits.

## Expected per vision vs Actual

- **Expected:** tests prove (a) the periodic timer retries a deferred task when
  the deferral condition clears, (b) `stopIdleMonitoring`/`dispose` cancels the
  timer so no further tasks are auto-retried, and (c) `systemMonitorServiceProvider`
  returns a valid `SystemMonitorService` and supports Riverpod override for
  dependency injection.
- **Actual:** none of the three are tested; `AgentFactory.create`-based provider
  tests leak a 30-second timer.

## Code analysis (file:line)

- `lib/core/services/llm_agent/idle_executor.dart:115-123` — `startIdleMonitoring`
- `lib/core/services/llm_agent/idle_executor.dart:120-123` — `stopIdleMonitoring`
- `lib/core/services/llm_agent/llm_agent.dart:117-119` — `dispose` calls
  `_idleExecutor.dispose` → `stopIdleMonitoring`
- `lib/core/providers/llm_providers.dart:28-31` — `systemMonitorServiceProvider`
- `lib/core/providers/llm_agent_providers.dart:152` — `startIdleMonitoring` call
- `test/core/providers/llm_agent_providers_test.dart:290` — agent test, no dispose

## Solidification criteria

- `flutter test test/core/services/llm_agent/idle_executor_test.dart` includes
  tests for `startIdleMonitoring` (timer retries deferred tasks) and
  `stopIdleMonitoring` (timer cancelled, no auto-retry), plus a `dispose`
  no-throw/no-leak assertion.
- `flutter test test/core/providers/llm_providers_test.dart` includes a test
  group for `systemMonitorServiceProvider` proving instantiation +
  `overrideWithValue` dependency injection.
- `flutter analyze` clean on touched files.
