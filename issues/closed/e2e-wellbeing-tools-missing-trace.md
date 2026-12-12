# Wellbeing tools lack real-implementation e2e traces through AgentLoop
Status: claimed by e2e-solidifier at 2026-10-19T22:35:13Z
## Vision ref

`docs/vision_next_term.md` §2.2 Acceptance criteria:
> "Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e trace
> proving it is reachable from a realistic student utterance."
>
> §3.1: `dry-run-test/scenario_<topic>.md` library with `PASS/PARTIAL/FAIL` trace
> against code (`file:line` refs) and a tool/context audit per scenario.

`docs/vision_next_term.md` §6 Roadmap order item 4: `e2e-*` fake-mode agentic harness.

## Closeness: DRIFTING

`ScheduleRestDayTool` and `WellbeingAdjustScheduleTool` are registered in
`llmAgentToolsProvider` (`lib/core/providers/llm_agent_providers.dart:135-155`)
and listed in `registeredToolNames` in `fakes.dart`. However, the only dispatch
test that covers them is the generic `RecordingTool` stub in
`tool_trace_coverage_test.dart:1875` ("every registered agent tool passes through
the AgentLoop dispatch") — which substitutes a stub for every name and never
exercises the real implementation's validation, L10n calls, `markRestDay`
delegation, or budget-aware callback wiring. No test feeds a realistic student
utterance ("schedule a rest day for tomorrow", "set a bedtime reminder for 22:00")
through the real tool and asserts the parsed args + result map.

The `dry-run-test/scenario_overworked_student.md` tool-audit table is also stale:
it says `wellbeing_adjust_schedule` is "missing", but the tool is now registered
at `llm_agent_providers.dart:137`.

## Severity

Minor — test-coverage gap; the tools ship but are not e2e-validated.

## Affected area

- `test/integration/agentic_e2e/tool_trace_coverage_test.dart`
- `dry-run-test/scenario_overworked_student.md`
- `test/integration/agentic_e2e/scenario_validation_test.dart`

## Description

`tool_trace_coverage_test.dart` has dedicated real-implementation trace tests for
20 of the 26 registered tools (SearchQuestionsTool, GenerateLessonBlocksTool,
ModifyPlanTool, GetAdherenceTrendsTool, GetLessonHistoryTool,
CreatePracticeSessionTool, GetSyllabusStructureTool, IngestPdfToKbTool,
EnqueueQuestionVariantsTool, PreGenerateLessonTool, RefreshMasteryTool,
SwitchSyllabusFocusTool, AddSubjectToPlanTool, SwitchProviderTool,
ReviewMistakesTool, SearchSourcesTool, ReadSourceContentTool, RevisitSourcesTool,
ExplainDifferentlyTool, SuggestPracticeTool). CreatePlanTool, ScheduleLessonTool,
GetStudentStatsTool, and GetWeakTopicsTool are covered in
`agentic_e2e_test.dart` instead.

**ScheduleRestDayTool** (`schedule_rest_day_tool.dart`) and
**WellbeingAdjustScheduleTool** (`wellbeing_adjust_schedule_tool.dart`) are the
only two registered tools with no real-implementation trace test in either file.
The generic dispatch test gives false confidence — it proves only that the name
is dispatchable, not that the real `execute()` works (date parsing, L10n fallback,
PlannerService delegation, reminder-type validation).

Additionally, `dry-run-test/scenario_overworked_student.md` Step 4 and its tool
audit table still describe `wellbeing_adjust_schedule` as missing, contradicting
the current code where it is registered and available.

## Student impact

A student saying "schedule a rest day for tomorrow" or "set a bedtime reminder
for 22:00" would trigger these tools in production, but no automated test
validates the real code path — including the validation-failure path (invalid
date string, invalid reminder type) that guards against bad LLM output. If a
regression broke date parsing or reminder-type validation, it would ship
silently.

## Steps to reproduce

1. Open `test/integration/agentic_e2e/tool_trace_coverage_test.dart`.
2. Search for `ScheduleRestDayTool` or `WellbeingAdjustScheduleTool` — no
   real-implementation trace tests exist (only `RecordingTool(name: 'schedule_rest_day')`
   and `RecordingTool(name: 'wellbeing_adjust_schedule')` in the generic dispatch loop).
3. Run `flutter test test/integration/agentic_e2e/tool_trace_coverage_test.dart —coverage`
   and observe 0% line coverage for `schedule_rest_day_tool.dart` and
   `wellbeing_adjust_schedule_tool.dart`.
4. Read `dry-run-test/scenario_overworked_student.md` — the tool audit table
   says `wellbeing_adjust_schedule` is "missing" (stale).

## Expected per vision vs Actual

- **Expected:** Each registered agent tool has a dedicated real-implementation
  e2e trace test through AgentLoop with a realistic student utterance, covering
  the happy path and at least one validation-failure path. The dry-run-test
  scenario file reflects the current tool registry.
- **Actual:** `ScheduleRestDayTool` and `WellbeingAdjustScheduleTool` have no
  real-implementation trace tests; the scenario `.md` is stale.

## Code analysis (file:line)

- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1875` — generic
  `RecordingTool` dispatch test covers all names but not real implementations.
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1866` — asserts
  `registeredToolNames` has 26 entries; `schedule_rest_day` and
  `wellbeing_adjust_schedule` are in the set but never traced with real tools.
- `lib/core/providers/llm_agent_providers.dart:135-155` — both tools registered
  in `llmAgentToolsProvider`.
- `lib/features/mentor/services/tools/schedule_rest_day_tool.dart:14` — tool
  implementation with date-parsing validation.
- `lib/features/mentor/services/tools/wellbeing_adjust_schedule_tool.dart:21` —
  tool implementation with reminder-type validation.
- `dry-run-test/scenario_overworked_student.md:31-34` — stale tool-audit gap
  claiming `wellbeing_adjust_schedule` is missing.
- `test/integration/agentic_e2e/scenario_validation_test.dart:303-331` — the
  scenario test already marks Step 4 as PASS (tools registered), but no
  real-implementation trace is asserted.

## Solidification criteria

- Add a `ScheduleRestDayTool` e2e trace test in `tool_trace_coverage_test.dart`:
  feed "schedule a rest day for tomorrow" through real AgentLoop, assert tool
  name, parsed `date` argument, result map `success: true`, and
  `FakePlannerService.markRestDayCallCount == 1`.
- Add an invalid-date path test asserting `success: false` and no crash.
- Add a `WellbeingAdjustScheduleTool` e2e trace test: feed "set a bedtime
  reminder for 22:00" through real AgentLoop, assert `reminderType: bedtime`,
  `time: "22:00"`, callback invoked, result `success: true`.
- Add an invalid-reminder-type path test asserting `success: false`.
- Update `dry-run-test/scenario_overworked_student.md` tool-audit table and
  validation results to reflect `wellbeing_adjust_schedule` as YES (registered).
- Update `scenario_validation_test.dart` to add trace tests that exercise the
  real `ScheduleRestDayTool` / `WellbeingAdjustScheduleTool` implementations
  through AgentLoop (not just name-set membership).
- `flutter test test/integration/agentic_e2e/` passes offline with zero keys.
