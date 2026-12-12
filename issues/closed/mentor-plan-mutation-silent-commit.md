# Mentor plan-mutation tools silently commit schedule changes without student confirmation

Status: claimed by vision-solidifier at 2026-11-15T02:14:34Z
**Vision ref:** `agent_must_read.md` §49-71 (Assistance / Mentor Mode) — binding rule:
> "This mode should NOT silently alter schedules or commitments without explicit
> user confirmation when important changes are involved."

Also `docs/vision_next_term.md` §4.3 guardrail: "prep never mutates schedules/commitments without explicit confirmation for important changes".

**Closeness:** FRAGILE — the `schedule_lesson` tool was hardened with a
proposal/confirmation-token flow (closed issue `mentor-schedule-tool-silent-commit`),
but the two tools that rewrite an *existing* plan still commit on the first
call. A single inferred utterance ("I've been busy", "Chemistry is too hard")
lets the model silently rescale every daily target, extend the plan, or
redistribute missed workload. The capability (mentor adjusts plans) is real;
its safety contract is absent, so it is deviating from vision, not getting closer.

**Severity:** major

**Affected area:** Mentor agent tools — `lib/features/mentor/services/tools/modify_plan_tool.dart`,
`lib/features/mentor/services/tools/add_subject_to_plan_tool.dart`
(registered in `lib/core/providers/llm_agent_providers.dart:172,180`).

**Description:**

`ModifyPlanTool.execute` dispatches straight into `_adjustPace` / `_extendPlan` /
`_redistribute` / `_changeTargets`, each of which calls `PlannerService` and
persists the rewritten plan. `AddSubjectToPlanTool.execute` immediately calls
`onAddSubject`, which regenerates the whole plan. Neither tool returns a
proposal first, neither accepts a confirmation token, and the mentor system
prompt only instructs the model to confirm for `schedule_lesson` (see
`MentorService._agentSchedulingRule`, `mentor_service.dart:326-333`). There is no
generic confirmation gate in `AgentLoop`/`ToolRegistry` either, so nothing
intercepts the mutation.

**Student impact:** A student says "I'm a bit behind" and the mentor agent can
silently change their daily study minutes, extend their roadmap, or move missed
work into the next three days without ever asking. Later the student finds a
schedule they never agreed to, breaking trust in the "persistent mentor"
promise and the explicit-consent guarantee.

**Steps to reproduce (student journey):**

1. Build a plan ("Learn IB Chemistry in 90 days"), open Mentor mode.
2. Type: "I'm feeling behind this week."
3. The agent may call `modify_plan` with `{"action": "redistribute", "missedMinutes": 120}`.
4. Observe: the plan's daily targets change immediately; no confirmation is
   requested and the reply says the workload was redistributed.
5. Same for "Actually add Biology too" → `add_subject_to_plan` regenerates the
   plan in one call.

**Expected per vision vs Actual in code:**

- Expected: the first tool call returns a proposal (`requiresConfirmation: true`
  + one-time token) and changes nothing; only a second call carrying that token
  after the student explicitly agrees applies the change. `schedule_lesson`
  already behaves this way (`schedule_lesson_tool.dart:15-22,128-194`).
- Actual: first call mutates the persisted plan and returns `success: true`
  (`modify_plan_tool.dart:67-94` dispatches to `:96-237`;
  `add_subject_to_plan_tool.dart:96-164`).

**Code analysis (file:line):**

- `lib/features/mentor/services/tools/modify_plan_tool.dart:66-94` — no token
  gate; every action executes immediately.
- `lib/features/mentor/services/tools/modify_plan_tool.dart:24-64` — schema has
  no `confirmationToken`.
- `lib/features/mentor/services/tools/add_subject_to_plan_tool.dart:95-164` —
  no token gate; calls `onAddSubject` on first invocation.
- `lib/features/mentor/services/tools/schedule_lesson_tool.dart:26-206` —
  reference implementation to mirror.
- `lib/features/mentor/services/mentor_service.dart:326-333` — system prompt
  only mentions `schedule_lesson` confirmation.
- `lib/core/services/llm_agent/agent_loop.dart` / `agent_tool.dart` — no generic
  confirmation enforcement.

**Solidification criteria (student terms):**

- When the mentor proposes a plan change (pace, extend, redistribute, targets,
  add subject), the student is asked to confirm and nothing changes until they
  do; the plan on disk is byte-identical before confirmation.
- A confirmation is single-use and bound to the exact proposed arguments, so an
  edited proposal cannot be applied with an old token.
- Unit tests prove: first call proposes and does not mutate; confirmed call
  mutates; mismatched/reused/expired token is refused; `add_subject_to_plan`
  follows the same contract.
- `flutter analyze` clean and affected tests pass.
