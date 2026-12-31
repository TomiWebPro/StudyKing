# Scenario: New user learns IB Chemistry in 90 days, no materials

**Persona:** New user, first launch

## Goal

> "I'm a new user opening StudyKing for the first time. I want to learn IB
> Chemistry in 90 days. I don't know what this program is about or what it
> can do."

## Step expectations

| Step | Expectation | Current code | Status |
|------|------------|-------------|--------|
| 1. On first launch, does the app explain itself or just show a blank screen? | App should show a welcome / onboarding flow that explains the AI-native tutoring and planning features before showing the main dashboard. | `lib/main.dart` shows `OnboardingDialog` (`lib/features/onboarding/`) on first launch: planning, adaptive practice, AI tutoring and the mentor tab are described (`onboardingDescription`, `onboardingMentorDesc`). | PASS |
| 2. Does it nudge me to upload content (PDFs, notes, question banks), or do I have to hunt for the feature? | A first-run coach should ask: "Upload your syllabus, textbook, or notes to get personalised lessons." The upload should be a prominent first action. | `lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart` — the first-run checklist has an "Upload material" step that opens `AppRoutes.upload`, as step 2 right after adding a subject. | PASS |
| 3. Can I just tell the planner "I want to learn IB Chemistry in 90 days" and have everything generated automatically? | Typing or speaking this utterance should trigger [CreatePlanTool] → PlannerService.generatePlan → plan saved → roadmap created. No manual subject/topic entry required. | `lib/features/mentor/services/tools/create_plan_tool.dart` and `PlannerService.generatePlan` cover the request once a provider is configured. `llmAgentProvider` (`lib/core/providers/llm_agent_providers.dart`) returns `null` while `canUseProvider` is false; the mentor then answers with `_buildEmptyStartGuidedMessage` and creates no plan. | PARTIAL |
| 4. Are lesson plans, lesson content, and practice questions auto-generated from the syllabus? | After plan creation, off-period prep should generate lesson blocks and question variants. `GenerateLessonBlocksTool` should be callable from the agent. | `lib/features/mentor/services/tools/generate_lesson_blocks_tool.dart` — tool exists and is registered. `test/integration/agentic_e2e/tool_trace_coverage_test.dart` traces `GenerateLessonBlocksTool` end-to-end through `AgentLoop` with a `fake `LessonAgentService`` in fake mode (no real LLM call). `registeredToolNames` includes `generate_lesson_blocks`. | PASS |
| 5. Does the system detect missing materials and guide me to fix that? | If no syllabus is uploaded, the agent should ask: "I don't have your IB Chemistry syllabus yet — would you like to upload it or shall I use a standard curriculum?" | `MentorContextBuilder` adds "You have no uploaded study materials. When the student asks about a course, suggest uploading a syllabus or using a standard curriculum." (golden: `mentor_chat_prompt_v1.txt`), and `MentorService._buildEmptyStartContext` tells the agent to offer a plan, a curriculum or an upload. `hasMeaningfulData()` counts uploaded sources. | PASS |

## Tool/context audit

### Tools needed vs. tools available

| Tool needed | Available? | File |
|---|---|---|
| `create_plan` (create a study plan from a natural-language goal) | YES | `lib/features/mentor/services/tools/create_plan_tool.dart` |
| `get_syllabus_structure` (extract syllabus from uploaded materials) | YES | `lib/features/mentor/services/tools/get_syllabus_structure_tool.dart` |
| `generate_lesson_blocks` (generate lesson content blocks) | YES | `lib/features/mentor/services/tools/generate_lesson_blocks_tool.dart` |
| `search_questions` (search question bank by topic) | YES | `lib/features/mentor/services/tools/search_questions_tool.dart` |
| `get_weak_topics` (identify weak areas) | YES | `lib/features/mentor/services/tools/get_weak_topics_tool.dart` |
| `schedule_lesson` (book a lesson slot) | YES | `lib/features/mentor/services/tools/schedule_lesson_tool.dart` |
| `get_student_stats` (overall progress stats) | YES | `lib/features/mentor/services/tools/get_student_stats_tool.dart` |

All seven tools exist and are registered in `llmAgentToolsProvider`
(`lib/core/providers/llm_agent_providers.dart`).

### Context the LLM needs vs. what AgentLoop injects

| Context needed | Injected? | File |
|---|---|---|
| Student profile (grade level, goals, subjects) | PARTIAL | `lib/core/services/llm_agent/agent_memory.dart` — AgentMemoryStore exists but is not populated on first launch. |
| Uploaded materials list (syllabus, textbooks, notes) | YES | `MentorContextBuilder._getSourceInventory()` reads the student’s sources and adds available material to the mentor context. |
| Mastery graph weak topics | YES (when API key set) | `lib/features/mentor/services/mentor_context_builder.dart` — calls `_masteryService.getWeakTopics`. |
| Existing plan / roadmap status | PARTIAL | `lib/features/mentor/services/mentor_context_builder.dart` — loads upcoming lessons and plan context but not ingestion state. |

The mentor context includes the student’s material inventory and an explicit message when the inventory is empty.

## Comprehension rubric

| Criterion | Assessment |
|---|---|
| Reading level | PASS — `lookupAppLocalizations` localised strings keep language at ~6th-grade level. |
| Actionability (one clear next action) | PARTIAL — `empty_dashboard_checklist.dart` numbers its steps, but the dialog and the dashboard still offer several entry points. |
| Confirmation discipline (no silent schedule changes) | PASS — `agent_must_read.md` §Mentor requires explicit confirmation; `MentorService.chat` sets `_pendingSchedule` / `_pendingPlan` and awaits confirmation. |

## Validation Results

Traced against code at `lib/features/onboarding/`, `lib/features/ingestion/`,
`lib/features/mentor/services/tools/create_plan_tool.dart`,
`lib/features/planner/services/planner_service.dart`,
`lib/core/providers/llm_agent_providers.dart`.

- Step 1: PASS — the first-launch dialog introduces planning, practice, AI tutoring and the mentor.
- Step 2: PASS — the dashboard checklist nudges to upload material and opens the upload screen.
- Step 3: PARTIAL — `create_plan` works with a provider; without one `llmAgentProvider` is `null` and the student only gets the guided first steps.
- Step 4: PASS — `GenerateLessonBlocksTool` is registered and traced through `AgentLoop` in `tool_trace_coverage_test.dart` (fake mode with `fake `LessonAgentService``).
- Step 5: PASS — an empty inventory is stated in the mentor prompt with the instruction to suggest a syllabus upload or a standard curriculum.

Tool audit: all 6 mentor tools exist and are registered. No missing-tools issue.
RESULT: all needed tools available (0 missing).
**Last re-traced:** 2026-12-31 against commit `f11219e01`
