# No agent tool wraps `addSubjectToPlan` — mentor cannot add a new subject to an existing plan through conversation
Status: claimed by sk-vision-solidifier at 2026-10-18T08:14:38Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §67 (Mentorship duties):
> "creating new courses or subject plans; modifying learning objectives"

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent *needed* vs tools it *had* (gap → new-tool issue)."

Dry-run-test scenario `scenario_longterm_user_accelerates.md` Step 2 (PARTIAL):
> "User says 'Actually, I want to study Biology instead of Physics.' The mentor should
> propose a new subject, preserving mastered topics and carrying forward relevant plan
> fragments." Code comment: "`addSubjectToPlan` exists and merges syllabus goals. No tool
> wraps this for the agent."

## Closeness: MISSING

The mentor `AgentLoop` has 25 registered tools (see `registeredToolNames` in `fakes.dart:128-157`) but **no `add_subject_to_plan` tool** is among them. When a student says "I want to study Biology instead of Physics," the agent needs to merge Biology into the existing subject-based plan — preserving mastered topics and carrying forward plan fragments. `PlannerService.addSubjectToPlan()` (`planner_service.dart:320`) performs exactly this merge (combining `SyllabusGoal` lists, extending the plan to the longest goal's duration, preserving plan ID and prior date ranges). However, no agent tool wraps this method, so the mentor agent cannot invoke it from conversation.

The existing tools do not cover this use case:
- `SwitchSyllabusFocusTool` (`switch_syllabus_focus`) sets the "active focus" for subsequent calls — it assumes the subject is already in the plan; it does not add a new subject.
- `CreatePlanTool` creates an entirely new plan (replacing the existing one), not a merge.
- `ModifyPlanTool` adjusts pacing/duration for an existing plan, not adding new subjects.

The only callers of `addSubjectToPlan` are: the UI layer (`planner_providers.dart:688-706` `PlanNotifier.addSubjectToPlan`) and the planner service test. No agent tool or `AgentLoop` path reaches it. A separate open issue (`planner-add-subject-regen-loses-state.md`) tracks state-loss bugs **when the method is called via UI** — this issue tracks the **missing agent tool wrapper** that prevents the agent from calling it at all in conversation.

## Severity

Major — a core mentorship duty ("creating new courses or subject plans") is unreachable through the agent; the student must leave the conversation and use the UI, breaking the agentic mentor journey.

## Affected area

- `lib/core/providers/llm_agent_providers.dart` — `llmAgentToolsProvider` (25 tools; `add_subject_to_plan` absent)
- `lib/features/mentor/services/tools/` — no `add_subject_to_plan_tool.dart` exists
- `test/integration/agentic_e2e/fakes.dart` — `registeredToolNames` (25 entries; `add_subject_to_plan` absent)
- `lib/features/planner/services/planner_service.dart:320` — `addSubjectToPlan()` exists but is only called from the UI notifier (`planner_providers.dart:688`), never from an agent tool
- `dry-run-test/scenario_longterm_user_accelerates.md` — Step 2 marked PARTIAL, no issue link

## Description

- `llmAgentToolsProvider` (`llm_agent_providers.dart:85-294`) registers 25 tools. The nearest equivalent is `SwitchSyllabusFocusTool` (line 166) which calls `focusService.setFocus()` — this sets which existing subject is "active" for the next tool calls, but does **not** add a new subject to the plan via `PlannerService.addSubjectToPlan`.
- `PlannerService.addSubjectToPlan()` (`planner_service.dart:320-374`) merges a new `SyllabusGoal` into an existing plan: it combines goals, computes the plan duration as the max of all goals (line 334-335), regenerates the plan via `generatePlanFromSyllabus`, and preserves the old plan ID and date ranges in metadata (line 357-361). This is the correct method for "I want to add Biology to my existing Physics plan."
- `PlanNotifier.addSubjectToPlan()` (`planner_providers.dart:688-714`) is the only caller — a UI-layer method that the student would trigger via a button, not via mentor conversation.
- `MentorService._checkAndHandlePlanningIntent()` (`mentor_service.dart:377-397`) keyword-scans for schedule/plan/reschedule intents but has no "add subject" intent branch. When the LLM has no tool to call, the conversation dead-ends.

## Student impact

A long-term student says "I want to study Biology instead of Physics." The mentor cannot propose adding Biology to the existing plan because no agent tool exists for it. The student must navigate to the Planner screen, find the "add subject" UI, and manually trigger regeneration — defeating the agentic mentor's purpose of handling study planning conversationally.

## Steps to reproduce

1. Load a plan with a single subject (e.g., Physics).
2. Ask the mentor: "Actually, I want to study Biology instead of Physics."
3. Observe: the mentor has `switch_syllabus_focus` (sets focus on an existing subject), `modify_plan` (adjusts pacing), and `create_plan` (creates a brand-new plan) — but no tool that calls `PlannerService.addSubjectToPlan()` to merge Biology into the existing plan while preserving masteries.
4. The `scenario_longterm_user_accelerates.md` Step 2 audit marks this PARTIAL: "addSubjectToPlan exists but no agent tool calls it." No issue was filed for this specific gap.

## Expected per vision vs Actual

- **Expected:** A registered `AddSubjectToPlanTool` (schema: `subjectId`, `subjectTitle`, `syllabusGoal`) that delegates to `PlannerService.addSubjectToPlan()`, appears in `registeredToolNames`, and is traceable through AgentLoop in `tool_trace_coverage_test.dart`. The mentor can say "I'll add Biology to your plan" and preserve Physics.
- **Actual:** `registeredToolNames` (`fakes.dart:128-157`) has 25 entries, none for `add_subject_to_plan`; `llmAgentToolsProvider` (`llm_agent_providers.dart:85-294`) has no `AddSubjectToPlanTool`; `scenario_validation_test.dart` has no test for the longterm-user Step 2 tool.

## Code analysis (file:line)

- `lib/features/planner/services/planner_service.dart:320-374` — `addSubjectToPlan()` exists and is unit-tested at `test/features/planner/services/planner_service_generation_test.dart:511` and `test/features/planner/providers/planner_providers_test.dart:1786`.
- `lib/features/planner/providers/planner_providers.dart:688-714` — `PlanNotifier.addSubjectToPlan()` is the only caller (UI-layer).
- `lib/core/providers/llm_agent_providers.dart:85-294` — 25 tools registered; no `AddSubjectToPlanTool`.
- `test/integration/agentic_e2e/fakes.dart:128-157` — `registeredToolNames` set of 25 names; `add_subject_to_plan` absent.
- `lib/features/mentor/services/mentor_keywords.dart:28-31` — `planKeywordsByLocale` has `['plan', 'roadmap', 'milestone']`; no "add subject" intent keyword triggers `addSubjectToPlan`.
- `dry-run-test/scenario_longterm_user_accelerates.md:16` — Step 2 PARTIAL: "addSubjectToPlan exists but no agent tool calls it."

## Solidification criteria

An `AddSubjectToPlanTool` exists at `lib/features/mentor/services/tools/add_subject_to_plan_tool.dart`, is registered in `llmAgentToolsProvider`, appears in `registeredToolNames`, and `scenario_validation_test.dart` asserts `add_subject_to_plan -> HAD`. A unit test at `test/features/mentor/services/tools/add_subject_to_plan_tool_test.dart` verifies it calls `PlannerService.addSubjectToPlan()` with the correct `SyllabusGoal`, delegates to a callback (per the `SwitchSyllabusFocusTool` pattern), and returns a success/result map. The longterm-user scenario Step 2 re-traces to PASS.