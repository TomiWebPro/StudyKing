# Empty user never reaches the agent — hasMeaningfulData gate short-circuits before any tool runs
Status: claimed by vision-solidifier at 2026-10-18T06:38:18Z (took over from sk-mentor-fixer, stale)
## Vision ref

`agent_must_read.md` §73-84 (planning as intelligent long-term flow) + `dry-run-test/scenario_new_user_learn_chemistry.md` steps 3-5 (new user with no materials should get auto-plan, lesson+questions, and syllabus-guided upload nudge).

## Closeness: DRIFTING

Mentor works once data exists; for a zero-data user it yields a generic string and returns before the `AgentLoop` ever runs, so `CreatePlanTool`/`GenerateLessonBlocksTool`/seed-curriculum are unreachable exactly when needed most. We are deviating: the empty-start journey fails in product flow, not in plan math.

## Severity

BLOCKER — empty-start ("learn chemistry, I have nothing") dead-ends.

## Affected area

- Mentor chat entry gate

## Description

`MentorService.chat()` (`mentor_service.dart:166-179`) calls `hasMeaningfulData()` (subjects exist OR attempts > 0) and, when false, yields `l10n.mentorNoSubjects` and `return`s before memory write, context build, or `_agent` invocation. No syllabus-guided prompt, no `CreatePlanTool` call, no seed-curriculum offer, no upload nudge in this path. Separately, null-agent when API key is empty (`llm_agent_providers.dart:138+`) makes all tools unreachable for a new user with no key configured.

## Student impact

A student with no syllabus and nothing uploaded types "I want to learn chemistry in a year" and gets a generic "add subjects" message instead of a guided plan, curriculum offer, or upload nudge. The product's hardest-needed guidance fires only after the student already did the work manually.

## Steps to reproduce

1. Fresh install, no subjects, no attempts.
2. Open Mentor, type "I want to learn chemistry in 365 days, I have nothing."
3. `hasMeaningfulData()` → false → generic `mentorNoSubjects` yielded; agent never invoked; no plan created.

## Expected per vision vs Actual

- **Expected:** zero-data message routes into a syllabus-guided flow (offer standard Chemistry seed, offer upload, or call `CreatePlanTool` + curriculum tool).
- **Actual:** generic string + early return; agent/tools bypassed.

## Code analysis (file:line)

- `lib/features/mentor/services/mentor_service.dart:154-164` `hasMeaningfulData()`; `:166-179` early-return gate.
- `lib/core/providers/llm_agent_providers.dart:138+` null agent when no API key.
- `lib/features/mentor/services/tools/create_plan_tool.dart:18-51` exists but unreachable in this path.

## Solidification criteria

Zero-data "learn chemistry in a year" produces either a seeded curriculum plan or an explicit guided choice (standard curriculum vs upload), via agent tools — never a dead-end string. Widget/service test proves the empty-user path reaches plan/curriculum tooling.
