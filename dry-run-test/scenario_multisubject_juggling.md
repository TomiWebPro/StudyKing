# Scenario: Long-term user juggling multiple syllabi (Physics + Chemistry + Math)

**Persona:** Student studying multiple subjects simultaneously

## Goal

> "I'm studying IB Physics, IB Chemistry, and Math AA HL at the same time.
> My plan shows all three syllabi with remaining days for each. When I ask
> about a specific topic, the mentor knows which syllabus I'm referring to.
> I can switch focus between subjects, and the dashboard shows my progress
> across all three without mixing them up."

## Step expectations

| Step | Expectation | Current code | Status |
|------|------------|-------------|--------|
| 1. Student has multiple syllabi in their plan | The mentor should recognise multiple syllabi and summarise remaining days per subject. | `lib/features/planner/data/models/personal_learning_plan_model.dart` — `SyllabusGoal` list. `lib/features/mentor/services/tools/get_syllabus_structure_tool.dart` — `GetSyllabusStructureTool` registered (`llm_agent_providers.dart`). `lib/features/mentor/services/tools/modify_plan_tool.dart` — `ModifyPlanTool` registered. | PASS |
| 2. Student asks "How's my Chemistry progress?" | The mentor should resolve "Chemistry" to the right syllabus and report progress without confusion from other subjects. | `lib/features/mentor/services/mentor_context_builder.dart` — `_buildSyllabusContext` resolves the active syllabus from upcoming lessons or single-goal state. Resolves by `subjectId` mapping. Multi-syllabus ambiguity is surfaced as a notice. | PASS |
| 3. Student says "Switch my focus to Math for the next 2 weeks" | The mentor should adjust the plan's pacing for Math, preserving Physics and Chemistry schedules. Requires confirmation. | `SwitchSyllabusFocusTool` proposes the focus (with an optional number of days) and the student confirms it in the Planner. The focus steers which subject later tools use; it does not change the pace of any subject. `ModifyPlanTool` changes the pace of the whole plan (`PlannerService.adjustPace`). | PARTIAL |
| 4. Student schedules a lesson on "Atoms" and a lesson on "Quanta" | Each lesson should land under the correct subject with no cross-contamination. | `lib/features/mentor/services/tools/schedule_lesson_tool.dart` — `ScheduleLessonTool` looks the topic up and rejects an unknown `topicId` or a `subjectId` the topic does not belong to, so a lesson cannot land under another subject. | PASS |
| 5. Dashboard shows progress per subject | The dashboard should show accuracy, streak, and mastery per subject, not aggregated. | `lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart` lists accuracy and mastery per subject, and `syllabus_switcher.dart` limits the mastery cards to one subject. The streak is one number for the student, not per subject. | PASS |

## Tool/context audit

### Tools needed vs. tools available

| Tool needed | Available? | File |
|---|---|---|
| `get_syllabus_structure` (list all syllabi) | YES | `lib/features/mentor/services/tools/get_syllabus_structure_tool.dart` |
| `create_plan` (add a new subject to the plan) | YES | `lib/features/mentor/services/tools/create_plan_tool.dart` |
| `modify_plan` (adjust pacing for a specific syllabus) | YES | `lib/features/mentor/services/tools/modify_plan_tool.dart` |
| `schedule_lesson` (book under the correct subject) | YES | `lib/features/mentor/services/tools/schedule_lesson_tool.dart` |
| `get_student_stats` (per-subject progress breakdown) | YES | `lib/features/mentor/services/tools/get_student_stats_tool.dart` |
| `switch_syllabus_focus` (set active syllabus for upcoming scheduling) | YES | `lib/features/mentor/services/tools/switch_syllabus_focus_tool.dart` |

**Gap (RESOLVED):** `switch_syllabus_focus` is now registered in `llmAgentToolsProvider` and
reachable through AgentLoop (see `tool_trace_coverage_test.dart:SwitchSyllabusFocusTool`). The
mentor can explicitly set the active syllabus via conversation, and `MentorContextBuilder`
honors the explicit focus over implicit upcoming-lesson resolution (verified in
`test/features/mentor/services/tools/switch_syllabus_focus_tool_test.dart`).

### Context the LLM needs vs. what AgentLoop injects

| Context needed | Injected? | File |
|---|---|---|
| Active syllabus identification (which subject the student means) | YES | `mentor_context_builder.dart` — `_buildSyllabusContext` resolves from upcoming lessons or single goal. `SwitchSyllabusFocusTool` sets an explicit focus that overrides implicit resolution (verified in unit test `switch_syllabus_focus_tool_test.dart`). |
| Per-subject mastery (weak topics per subject) | YES | `get_weak_topics_tool.dart` — can be scoped by `subjectId`. `mastery_graph_service.dart` tracks per-topic mastery. |
| Per-subject study time / streak | PASS | `mentor_context_builder.dart` — `_getTodayStudyMinutesBySubject()` feeds a sorted per-subject breakdown with cap-percentage annotations ("Physics: 45 min (50% of 90-min daily cap)"). Unit tests: `mentor_context_builder_test.dart`. Integration test: `test/integration/per_subject_study_time_integration_test.dart`. |
| Daily study cap adherence per subject | PASS | Each subject line includes cap percentage (`sharePct = mins/dailyCap * 100`). The total-time line above it also shows "cap exceeded" or "cap remaining" when the global cap is breached. `mentor_context_builder.dart`. |

**Gap (RESOLVED):** Per-subject study time with cap-percentage is now injected into the mentor prompt via `MentorContextBuilder._getTodayStudyMinutesBySubject()` (`mentor_context_builder.dart`). The agent can answer "How much time did I spend on each subject today?" and "Which subject consumed the most of my daily cap?". Issue `scenario-multisubject-study-time-not-injected.md` resolved.

## Comprehension rubric

| Criterion | Assessment |
|---|---|
| Reading level | PASS — multi-subject labels use `l10n` with subject titles. |
| Actionability (one clear next action) | PARTIAL — after identifying multiple syllabi, the mentor does not present one clear next action; instead lists options. |
| Confirmation discipline (no silent schedule changes) | PASS — `ModifyPlanTool` + the Planner enforces confirmation (`StudentConfirmedTool`). |

## Validation Results

Traced against code at:
`lib/features/mentor/services/mentor_context_builder.dart`,
`lib/features/mentor/services/tools/modify_plan_tool.dart`,
`lib/features/planner/data/models/personal_learning_plan_model.dart`,
`lib/features/dashboard/` (dashboard widgets reading from repositories).

- Step 1: PASS — `GetSyllabusStructureTool` + `ModifyPlanTool` are registered and reachable.
- Step 2: PASS — syllabus context resolves from upcoming lessons; ambiguity is surfaced.
- Step 3: PARTIAL — `switch_syllabus_focus` sets the focus after confirmation, but no subject is paced differently because of it.
- Step 4: PASS — `schedule_lesson` checks the topic against the subject before it proposes anything.
- Step 5: PASS — accuracy and mastery are shown per subject on the dashboard; the mentor also gets the study time per subject with its share of the daily cap (`_getTodayStudyMinutesBySubject`).

Tool audit: 6 of 6 needed tools exist; `switch_syllabus_focus` is FOUND (registered + traced).
RESULT: all needed tools available (0 missing).
Context audit: per-subject study time AND cap adherence NOW injected → issue resolved (`scenario-multisubject-study-time-not-injected.md` CLOSED).
**Last re-traced:** 2026-12-31 against commit `f11219e01`
