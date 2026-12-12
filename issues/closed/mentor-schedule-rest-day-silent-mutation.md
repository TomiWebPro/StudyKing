# Mentor `schedule_rest_day` agent tool mutates the plan on first call — confirmation is prompt-only, not enforced

Status: claimed by sk-vision-solidifier at 2026-11-16T02:16:04Z
## Vision ref

`agent_must_read.md` §Mentor Mode:
> "This mode should NOT silently alter schedules or commitments without explicit
> user confirmation when important changes are involved."

`agent_must_read.md` §Mentor Mode (wellbeing):
> "System should nudge student to keep learning whilst prevent student from
> overworking and stress."

`docs/vision_next_term.md` §3.1 comprehension rubric:
> "confirmation discipline (no silent schedule changes — see
> `agent_must_read.md` §Mentor)."

## Closeness: FRAGILE

The codebase now enforces the confirmation contract at the code level for three
plan-mutating agent tools — `schedule_lesson`, `modify_plan`, and
`add_subject_to_plan` — via `ConfirmationGate` (single-use, argument-bound
tokens; see `lib/core/services/llm_agent/confirmation_gate.dart` and commits
`7bd8886`, `d033df3`). `schedule_rest_day` is the last plan-mutating tool that
still commits on its first invocation: its only safeguard is a sentence in the
tool description asking the LLM to call it "only after the student explicitly
confirms". A prompt instruction is not a guarantee — the same model can emit the
tool call in the same turn the student mentions being tired, which is exactly
the failure mode the gate was built to make impossible. The wellbeing journey
therefore still drifts from the vision's strongest safety guarantee even though
sibling tools are solid.

## Severity

Major — an overworked student's plan (daily targets, focus, rest day) can be
silently rewritten by a conversational turn, and the tool result then reports
success as if the student had agreed.

## Affected area

- `lib/features/mentor/services/tools/schedule_rest_day_tool.dart`
- `lib/core/providers/llm_agent_providers.dart` (registers `ScheduleRestDayTool`
  for the mentor/quick-guide agent)
- `lib/features/planner/services/planner_service.dart` (`markRestDay` zeroes the
  day's `targetMinutes`/`targetQuestions` and rewrites `focus`)

## Description

`ScheduleRestDayTool.execute` parses the date and immediately calls
`PlannerService.markRestDay(date)` (`schedule_rest_day_tool.dart:76`). There is
no proposal step, no confirmation token, and no pending-action record. The class
doc-comment states the assumption explicitly: "confirmation is handled in the
mentor conversation (the LLM only calls this tool after the student confirms)"
(`schedule_rest_day_tool.dart:10-13`).

`PlannerService.markRestDay` is not a harmless read: it finds the daily plan for
the target calendar day and replaces it with `isRestDay: true,
targetMinutes: 0, targetQuestions: 0, focus: <localized rest label>`
(`planner_service.dart:1096-1118`). That is an alteration of the student's
commitments — precisely what the vision says requires explicit confirmation.

Sibling tools already solve this with `ConfirmationGate`:
`modify_plan_tool.dart:128-159` and `add_subject_to_plan_tool.dart:156-183`
propose on the first call, return `requiresConfirmation: true` plus a one-time
token, and only mutate after `_gate.consume(token, args)` succeeds.
`ScheduleRestDayTool` is the odd one out.

## Student impact

A student writes "I'm exhausted, I studied until 2am" in mentor chat. The model
may call `schedule_rest_day` for today/tomorrow immediately. The plan for that
day is rewritten (targets set to zero, focus changed) and the tool returns
`success: true`, so the model tells the student "I've scheduled a rest day for
you" — a schedule change the student never confirmed. If the student wanted to
study anyway, their plan has already been altered.

## Steps to reproduce

1. Create a study plan with a daily plan for tomorrow.
2. Open Mentor chat with a configured model.
3. Send: "I'm exhausted from studying late — I need a break."
4. The agent chooses `schedule_rest_day` with tomorrow's date.
5. Observe: `PlannerService.markRestDay` runs during the same turn, before any
   student confirmation; tomorrow's `DailyPlan.targetMinutes` is now `0` and
   `isRestDay` is `true`. The tool result has `success: true`.

## Expected per vision vs Actual in code

- **Expected:** the first `schedule_rest_day` call returns a proposal
  (`requiresConfirmation: true` + one-time token) and does not touch the plan;
  only a later call echoing that token after the student agrees calls
  `markRestDay`.
- **Actual:** the first call calls `markRestDay` directly and reports success.

## Code analysis (file:line)

- `lib/features/mentor/services/tools/schedule_rest_day_tool.dart:10-13` —
  comment claims confirmation is guaranteed by conversation discipline only.
- `lib/features/mentor/services/tools/schedule_rest_day_tool.dart:28-32` —
  description instructs the model to confirm first, but does not enforce it.
- `lib/features/mentor/services/tools/schedule_rest_day_tool.dart:76` — first
  call invokes `PlannerService.markRestDay`.
- `lib/features/planner/services/planner_service.dart:1096-1118` — `markRestDay`
  rewrites the day's targets and focus.
- `lib/core/services/llm_agent/confirmation_gate.dart:1-60` — existing shared
  single-use, argument-bound confirmation primitive the tool should reuse.
- `lib/features/mentor/services/tools/modify_plan_tool.dart:128-159` — reference
  proposal/consume implementation.
- `test/features/mentor/services/tools/schedule_rest_day_tool_test.dart:17-34` —
  current test asserts the silent first-call commit.
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1935-2000` and
  `test/integration/agentic_e2e/scenario_validation_test.dart:461-500` — e2e
  traces assert `markRestDayCallCount == 1` on the first call.

## Solidification criteria

A student who asks the mentor for a rest day sees a proposal first, and the
daily plan is not mutated until a later conversational turn echoes a one-time
confirmation token. Unit tests prove:

- the first `schedule_rest_day` call never invokes `PlannerService.markRestDay`
  and returns `requiresConfirmation: true` plus a token;
- an unknown/expired token never mutates the plan;
- the issued token marks the rest day exactly once and is then rejected
  (single-use);
- a proposal whose date changed cannot be confirmed with the old token;
- malformed/missing dates still fail validation without mutating.

The tool description must tell the model to present the proposal and ask for
explicit confirmation before echoing the token. The agentic e2e traces must be
updated to the two-step flow (proposal, then confirm) so they prove the
confirmation discipline end to end rather than the old silent commit.
