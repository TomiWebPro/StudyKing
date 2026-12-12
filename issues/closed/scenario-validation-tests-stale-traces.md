# Scenario validation tests use hardcoded tool lists instead of re-tracing current code — false FAIL traces for already-built capabilities

Status: claimed by sk-e2e-scenario-fixer at 2026-10-16T10:54:54Z
## Vision ref

`docs/vision_next_term.md` §3.1 (Validator loop):
> "Validator loop: a scheduled agent re-traces scenarios against current code,
> marks `COMPLETED/PARTIAL/NOT_COMPLETED`, deletes done scenarios (>80%
> complete), files `issues/open/dry_run_*.md` for the rest."

`docs/vision_next_term.md` §3.2 (Acceptance criteria):
> "Quarterly prompt/tool review driven by scenario scores, not vibes."

## Closeness: FRAGILE

Vision §3.1 explicitly requires the validator to "re-trace scenarios against current
code." The current validation tests do **not** do this — they hardcode tool lists and
system-state assertions as static snapshots taken at an earlier point in time. Since
the codebase moved forward (ScheduleRestDayTool added, 4 prep tools registered,
SystemMonitorService built), these hardcoded snapshots now produce **false FAIL traces**
— they report capabilities as MISSING/FAIL that are in fact present. This undermines the
entire scenario-driven review process §3.2 depends on ("driven by scenario scores, not
vibes"): a builder reading the stale trace would implement `schedule_rest_day` and
build a SystemMonitorService that already exist.

## Severity

Medium — not a production crash or student-facing bug, but the scenario scoring system
that §3.2 says should drive the quarterly review is reporting stale results, so the
"not vibes" principle is violated and effort is misdirected.

## Affected area

- `test/integration/agentic_e2e/scenario_validation_test.dart:237-250` —
  `availableTools` hardcoded as 11 tools, omits `schedule_rest_day` (added in
  `lib/core/providers/llm_agent_providers.dart:65`, commit `0d574e5`).
  Asserts `schedule_rest_day -> MISSING` (line 257) — **false**.
- `test/integration/agentic_e2e/scenario_validation_test.dart:269-281` —
  `availableTools` hardcoded as 11 tools, omits the 4 prep tools (registered in
  `llm_agent_providers.dart:107-133`, commit `673eb51`). The `switch_provider`
  audit at line 288 is still correct (tool genuinely missing), but the
  `availableTools` snapshot is stale.
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1027,1055,1059-1075` —
  asserts `allToolNames hasLength(15)` and `realToolNames` contains 15 entries,
  but `llmAgentToolsProvider` now registers 16 tools (including
  `schedule_rest_day`). The test passes only because both sets are hardcoded
  consistently — it never reads from the real provider.
- `test/integration/agentic_e2e/prompt_regression_test.dart:389-391` —
  the "Provider-config scenario verdict trace" hardcodes
  `'Step 5: FAIL — no SystemMonitorService'` — **false**, the service exists at
  `lib/core/services/system_monitor_service.dart:20` (commit `895e7bc`).

## Student impact

A builder reads the scenario validation trace and sees: "schedule_rest_day ->
MISSING" and "no SystemMonitorService." They may spend effort implementing a tool
and a service that already exist, or mark a scenario as FAIL when the underlying
capability is COMPLETED. The quarterly prompt/tool review driven by "scenario
scores" is fed stale data, so prioritization decisions are misled. More broadly,
the scenario validation harness cannot reliably tell the team which gaps are real
and which are already fixed.

## Steps to reproduce (real student journey)

1. The overworked-student scenario (`dry-run-test/scenario_overworked_student.md`
   Step 4) asks: "Can the mentor schedule a rest day?" The audit at
   `scenario_validation_test.dart:257` asserts the answer is "MISSING."
2. But `ScheduleRestDayTool` **is** registered at `lib/core/providers/llm_agent_providers.dart:65`
   and `ScheduleRestDayTool` extends `AgentTool` (same pattern as all mentor tools).
3. Run the scenario validation test — it passes (asserting allPass is false due to
   unrelated `switch_provider` gap) but the trace prints a **false FAIL** for
   `schedule_rest_day`.
4. Similarly, the provider-config verdict trace at `prompt_regression_test.dart:389`
   hardcodes "no SystemMonitorService" even though
   `lib/core/services/system_monitor_service.dart` and its provider at
   `lib/core/providers/llm_providers.dart:28` both exist.

## Expected per vision vs Actual

- **Expected (§3.1):** The validator re-traces each scenario against the **current**
  `llmAgentToolsProvider` tool set and the current service inventory, not a
  hardcoded snapshot. When a tool like `schedule_rest_day` is registered, the
  scenario trace updates from MISSING to FOUND automatically — no manual test edit
  required.
- **Actual:** Tests hardcode tool lists and system-state assertions as static sets.
  When `ScheduleRestDayTool`, the 4 prep tools, and `SystemMonitorService` were
  added (commits `0d574e5`, `673eb51`, `895e7bc`), the validation tests were not
  updated, so they continue to emit stale FAIL/MISSING traces.

## Code analysis (file:line)

- `lib/core/providers/llm_agent_providers.dart:65` —
  `ScheduleRestDayTool` registered (contradicts the audit).
- `lib/core/providers/llm_agent_providers.dart:107-133` —
  `IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`,
  `PreGenerateLessonTool`, `RefreshMasteryTool` registered (contradicts the
  `availableTools` snapshot).
- `lib/core/services/system_monitor_service.dart:20` —
  `abstract class SystemMonitorService` exists (contradicts the hardcoded
  "no SystemMonitorService" trace).
- `lib/core/providers/llm_providers.dart:28-31` —
  `systemMonitorServiceProvider` wired into the provider tree.
- `test/integration/agentic_e2e/scenario_validation_test.dart:237-260` —
  hardcoded `availableTools` set (11 tools, no `schedule_rest_day`);
  asserts `schedule_rest_day -> MISSING` at line 257.
- `test/integration/agentic_e2e/scenario_validation_test.dart:269-281` —
  hardcoded `availableTools` set (11 tools, no prep tools).
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1027` —
  comment says "all 15 agent tools"; line 1056 asserts `hasLength(15)`.
- `test/integration/agentic_e2e/prompt_regression_test.dart:388-391` —
  hardcoded trace: `'Step 5: FAIL — no SystemMonitorService'`.

## Solidification criteria

The scenario validation tests dynamically read the set of registered tools from
`llmAgentToolsProvider` (e.g. via a `ProviderContainer` in the test or by
importing the same tool-registration list) instead of hardcoding a snapshot, so
that when a new tool is registered the scenario audit reflects it without manual
test edits. The "no SystemMonitorService" verdict trace is replaced with an
actual check `SystemMonitorService` is registered in the provider tree
(`systemMonitorServiceProvider`). After the fix, re-running the overworked-student
scenario audit reports `schedule_rest_day -> FOUND` and the provider-config
verdict trace reports Step 5 as PASS (heavy prep defers under CPU pressure via the
wired `IdleExecutor` + `SystemMonitorService`). The
`tool_trace_coverage_test` asserts against the real provider count (16), not a
hardcoded 15.
