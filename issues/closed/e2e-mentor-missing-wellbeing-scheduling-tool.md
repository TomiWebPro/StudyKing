# No agent tool for wellbeing-driven rest-day scheduling — mentor cannot propose or confirm rest days

Status: claimed by sk-wellbeing-solidifier at 2026-10-16T08:20:51Z
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

Dry-run-test scenario `scenario_overworked_student.md` Step 4 (FAIL):
> "System should recommend an automatic rest day: 'Your study load has been high. I've
> scheduled a rest day for you tomorrow' — Must require confirmation."

`agent_must_read.md` §Mentor:
> "This mode should NOT silently alter schedules or commitments without explicit user
> confirmation when important changes are involved."

## Closeness: MISSING

The mentor agent has 11 registered tools (`llmAgentToolsProvider`,
`lib/core/providers/llm_agent_providers.dart:27-83`), including `ScheduleLessonTool`,
`CreatePlanTool`, `ModifyPlanTool`, but **no tool to schedule a rest day or set a
wellbeing reminder**. The `MentorWellbeingService` can generate nudges but cannot
proactively schedule rest days. The mentor LLM has no tool to call when it wants to
suggest "I've scheduled a rest day for tomorrow — confirm or adjust."

## Severity

Major — prevents the mentor from acting on detected overwork; wellbeing nudges are read-only,
not actionable.

## Affected area

`lib/core/providers/llm_agent_providers.dart:27-83` (tool registry).
Missing tool in `lib/features/mentor/services/tools/` — no `*rest_day*` or
`*wellbeing*` tool exists.

## Student impact

A student studying 2am nightly, streak at risk, receives a wellbeing nudge but the mentor
cannot propose a rest day and ask for confirmation. The student must manually reschedule
via the planner UI, breaking the conversational flow.

## Steps to reproduce

1. Student studies past 22:00 for 5+ consecutive days.
2. Open mentor chat and type "I'm exhausted."
3. Observe: mentor can empathise and detect overwork (via wellbeing service) but cannot
   call a tool to schedule a rest day — the tool simply does not exist.

## Expected per vision vs Actual

- **Expected:** A `ScheduleRestDayTool` (or `WellbeingAdjustScheduleTool`) registered in
  `llmAgentToolsProvider` that proposes a rest day and awaits explicit confirmation.
- **Actual:** No such tool exists. `MentorWellbeingService._checkOverwork`
  (`lib/features/mentor/services/mentor_wellbeing_service.dart:57-72`) generates a nudge
  message only — it cannot schedule anything.

## Code analysis

- `lib/core/providers/llm_agent_providers.dart:27-83` — tool registry; no wellbeing/rest-day
  tool registered.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:57-72` — `_checkOverwork`
  only creates a nudge record, no scheduling capability.
- `lib/features/mentor/services/mentor_service.dart:387-395` —
  `checkWellbeingAndGenerateNudges()` calls wellbeing service but cannot schedule rest days.

## Solidification criteria

A student who says "I'm exhausted" to the mentor gets a response like: "I can schedule a
rest day for tomorrow to protect your sleep. Confirm?" — and confirmation triggers a
rest-day entry in the plan without silent changes.
