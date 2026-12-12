# No `switch_syllabus_focus` agent tool — mentor cannot set active syllabus for subsequent calls

Status: claimed by e2e-agentic-builder at 2026-10-18T07:55:36Z (took over from sk-focus-solidifier, stale)
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

`docs/vision_next_term.md` §3.2 (Scenario coverage bar):
> "Every FAIL/PARTIAL maps to one issues/open/*.md."

Dry-run-test scenario `scenario_multisubject_juggling.md` Step 3 (PARTIAL):
> "Student says 'Switch my focus to Math for the next 2 weeks' — the mentor should adjust
> the plan's pacing for Math, preserving Physics and Chemistry schedules."

## Closeness: MISSING

The mentor `AgentLoop` has 17 registered tools (see `registeredToolNames` in `fakes.dart:128-148`)
but **no `switch_syllabus_focus` tool** is among them. When a student studying multiple syllabi
(Physics + Chemistry + Math) says "Switch my focus to Math," the mentor can only reach for
`modify_plan` (which adjusts pacing with confirmation) — it has no tool to explicitly set which
syllabus is the "active" context for the next scheduling or question-selection call. The
`mentor_context_builder.dart` (`_buildSyllabusContext`) resolves the active syllabus implicitly
from upcoming lessons or single-goal state, but cannot be told by the LLM that "Math" is now the
focus for the next 2 weeks.

## Severity

Medium — multi-subject students cannot steer the active syllabus through conversation; the mentor
must rely on implicit resolution or full `modify_plan` calls instead of an explicit focus switch.

## Affected area

- `lib/core/providers/llm_agent_providers.dart` — `llmAgentToolsProvider` (17 tools; `switch_syllabus_focus` absent)
- `test/integration/agentic_e2e/fakes.dart` — `registeredToolNames` (17 entries; `switch_syllabus_focus` absent)
- `test/integration/agentic_e2e/scenario_validation_test.dart` — lines 942–948 and 971–976 audit `switch_syllabus_focus -> MISSING`

## Student impact

A student juggling IB Physics, IB Chemistry, and Math AA HL says "For the next 2 weeks, focus on
Math" and the mentor cannot record that shift — it can only call `modify_plan` (with confirmation)
and hope the next tool call infers the right subject. There is no explicit `switch_syllabus_focus`
the LLM can invoke to set an active-syllabus flag for subsequent calls.

## Steps to reproduce

1. Load a plan with multiple syllabi (Physics, Chemistry, Math).
2. Ask the mentor: "Switch my focus to Math for the next 2 weeks."
3. Observe: the mentor has no `switch_syllabus_focus` tool registered. It can call `modify_plan`
   (pacing) or `schedule_lesson` (with `subjectId`), but cannot set an explicit "active syllabus"
   that subsequent tool calls would honor.

## Expected per vision vs Actual

- **Expected:** A registered `SwitchSyllabusFocusTool` that sets the active syllabus focus
  (subjectId + optional duration), so the mentor can invoke it after the student says "focus on
  Math" and subsequent scheduling / question calls default to that syllabus.
- **Actual:** `registeredToolNames` in `fakes.dart:128-148` does not include
  `switch_syllabus_focus`; `scenario_validation_test.dart:942-948` asserts
  `switch_syllabus_focus -> MISSING`.

## Code analysis (file:line)

- `lib/core/providers/llm_agent_providers.dart` — `llmAgentToolsProvider` lists 17 tools; no
  switch-syllabus-focus entry.
- `test/integration/agentic_e2e/fakes.dart:128-148` — `registeredToolNames`: 17 entries,
  `switch_syllabus_focus` absent (`wellbeing_adjust_schedule` registered at line ~112 as a
  comparable example).
- `test/integration/agentic_e2e/scenario_validation_test.dart:942-948` — test
  `'Step 5: switch_syllabus_focus tool is MISSING'` asserts `audit` contains
  `'switch_syllabus_focus -> MISSING'`.
- `test/integration/agentic_e2e/scenario_validation_test.dart:971-976` — duplicate assertion in
  the verdict-trace test for the multisubject-juggling scenario.
- `dry-run-test/scenario_multisubject_juggling.md:34` — tool audit table:
  `switch_syllabus_focus` MISSING.
- `lib/features/mentor/services/mentor_context_builder.dart:285-336` —
  `_buildSyllabusContext` resolves active syllabus implicitly but cannot be set explicitly by the
  LLM.

## Solidification criteria

A `SwitchSyllabusFocusTool` exists, is registered in `llmAgentToolsProvider`, appears in
`registeredToolNames`, and `scenario_validation_test.dart` assertions for
`switch_syllabus_focus -> MISSING` are updated to `switch_syllabus_focus -> FOUND`. A unit test at
`test/features/mentor/services/tools/switch_syllabus_focus_tool_test.dart` verifies it sets the
active syllabus and that `mentor_context_builder.dart` honors the explicit focus over implicit
resolution.
