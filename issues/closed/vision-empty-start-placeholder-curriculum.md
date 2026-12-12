# Empty-start Chemistry yields 20 placeholder topics, not a curriculum — no LLM roadmap/seed-curriculum/web tool
Status: claimed by opencode-agent at 2026-10-17T01:28:00Z
## Vision ref

`agent_must_read.md` §73-84 ("I want to learn Organic Chemistry in 180 days" → estimate workload, break into schedules, generate lesson pathways, assign practice) + §9 (validate AI content) + `docs/vision_next_term.md` §4.3 (auto-created artefacts marked `ai-generated + validation status`).

## Closeness: MISSING

Static seeds exist for exact-name matches; LLM curriculum generation does not. Zero-input planning falls back to fake topics with fake IDs, zero questions/lessons, and naive `15q/day` arithmetic — while workload estimators and resolvers that could ground it sit unused on this path.

## Severity

BLOCKER — "learn chemistry in a year with nothing" cannot succeed.

## Affected area

- Curriculum generation for empty-start

## Description

- Empty-mastery fallback (`personal_learning_plan_service.dart:347-477`): real-topic lookup by name match (`:355-376`), else `defaultTopicCount=(totalDays/7).ceil().clamp(3,20)` → 20 for 365d; `'$courseName - Topic $i'` placeholders (`:390-392`), `topicId='generated_${day}_$studentId'` (`:414-416`), `subjectId=''` (`:417`), round-robin no sequencing (`:413`), `estimatedCoverage` 0.3 (`:445-452`), `empty_mastery_fallback:true` metadata. `generatePlan` swallows failure to `Result.success(null)` (`planner_service.dart:261-263`).
- No LLM curriculum tool: `CreatePlanTool:18-51` forwards course/days/hours to `generatePlan`; `GenerateLessonBlocksTool`/`PreGenerateLessonTool` require subjectId/topicId; `GetSyllabusStructureTool:30-97` is read-only; grep `generate.*curriculum|syllabus.*generat|roadmap.*LLM|from.scratch` in `lib/` → zero hits. `createRoadmap:378-446` slices existing topic IDs arithmetically.
- Static seeds (`curriculum_seed_data.dart:30-620`, IB Chem 21 topics) trigger only on manual subject-create name match (`subject_selection_screen.dart:114-144`); mentor/agent never calls them.
- No `web_search`/`fetch_url`/`seed_curriculum` agent tool (16 tools in `llm_agent_providers.dart:64-135`, none web/curriculum); URL ingest requires user-pasted URLs (`upload_screen.dart:185-224`).
- Workload on this path is `15q/day + hours×60min` (`study_utils.dart:14-17`, hardcoded in `planner_service.dart:254,286,341`); `SyllabusResolver.estimateWorkload:254-334` (flat 45min/topic weighted) and `MasteryRemainingLessonsEstimator` are advisory/bypassed; zero-question state reports `overallMastery=1.0, lessonsRemaining=0` (`remaining_workload_estimator.dart:107-109`) — "done" when nothing exists.

## Student impact

"I want to learn chemistry in a year, I have nothing" produces 20 fake topics with no lessons/questions and a naive daily spread. The student cannot actually achieve the goal from this output.

## Steps to reproduce

1. No subjects, no uploads. Request "learn chemistry in 365 days".
2. Plan contains `Chemistry - Topic 1…20` with `generated_` IDs, empty `reviewQuestionIds`, no linked questions.
3. No curriculum proposal, no web sourcing, no validation status, workload = placeholder arithmetic.

## Expected per vision vs Actual

- **Expected:** agent-callable curriculum generation (seed-wrap + LLM roadmap with validation flag), optional web sourcing (or explicit no-autonomous-web stance), estimator-driven workload with real topic IDs.
- **Actual:** placeholders + naive arithmetic; estimators disconnected; no generation/validation tooling.

## Code analysis (file:line)

- `lib/features/planner/services/personal_learning_plan_service.dart:164-175,218-229,347-477`.
- `lib/features/planner/services/planner_service.dart:241-270,378-446`.
- `lib/features/subjects/data/curriculum_seed_data.dart:30-268,622-629`.
- `lib/core/providers/llm_agent_providers.dart:64-135`.
- `lib/core/utils/study_utils.dart:14-17`.

## Solidification criteria

Empty-start Chemistry produces a real topic roadmap (seed-backed or LLM-generated with `ai-generated + validation status`), estimator-driven daily targets, and linked lesson/question pathways — or an explicit guided choice to that end. Test asserts zero placeholders in the empty-start output.
