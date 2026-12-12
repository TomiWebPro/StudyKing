# Year-long plan doesn't scale — single Hive blob, O(days×topics) generation, 365 cards rendered eagerly
Status: claimed by vision-solidifier at 2026-10-18T05:09:41Z
## Vision ref

`agent_must_read.md` §73-84 (long-term plans, e.g. 180 days, with adherence tracking) + §104 (responsive, polished, production-quality across all screen sizes).

## Closeness: FRAGILE

365-day plans generate and display; they do so as one giant object with sequential per-day I/O and eager widget inflation. Nominal 365 support (clamp proves intent) with demo-scale performance characteristics.

## Severity

Major — year-plan performance + render robustness.

## Affected area

- Planner generation, storage, rendering

## Description

- Generation `O(days×topics)` sequential awaits: `_generateDailyPlans` (`personal_learning_plan_service.dart:895-983`) loops `1..durationDays` with per-topic per-day `_getReadinessScore:926`, `_getTopicTitle:947`, `_getReviewUrgency:948`, `_getSubjectId:949` round-trips; `_linkQuestionsToDailyPlans:542-591` loads all questions then loops 365 days (`take(3)` review + `take(2)` stretch).
- Storage is one Hive object: `PersonalLearningPlan` with `List<DailyPlan>` (`personal_learning_plan_model.dart:3-13,160-186`); every `loadPlan` deserializes all 365 days (`plan_repository.dart:24-39`, `box.values.where`, no lazy/paged load). `Source` similarly stores content+extractedText+chunks(JSON)+summary in one object (`source_model.dart:16,42,52-56`).
- Rendering is eager: `daily_plans_section.dart:32-45` spreads `plan.dailyPlans.map(DailyPlanCard)` into `Column+SingleChildScrollView` — 365 cards built at once, not `ListView.builder`. Question bank/dashboard/practice all `getAll()` + in-memory filter, no pagination (`question_bank_screen.dart:107-154`, `practice_data_service.dart:51,64,85`, `dashboard_service.dart:143-145`).

## Student impact

Year-plan generation stalls, plan screen janks/OOMs on low-end devices, and every load pays full-deserialize + full-filter cost that grows with the student's content.

## Steps to reproduce

1. Generate a 365-day plan with several topics.
2. Observe thousands of sequential Hive round-trips during generation.
3. Open the plan → 365 `DailyPlanCard`s inflated eagerly in one scroll view.

## Expected per vision vs Actual

- **Expected:** paged/lazy plan loading, batched generation, virtualized day list + question bank, bounded per-load cost.
- **Actual:** single-blob deserialize, sequential generation, eager 365-card column, `getAll()` everywhere.

## Code analysis (file:line)

- `lib/features/planner/services/personal_learning_plan_service.dart:542-591,895-983`.
- `lib/features/planner/data/models/personal_learning_plan_model.dart:3-13,160-186`.
- `lib/features/planner/presentation/widgets/daily_plans_section.dart:32-45`.
- `lib/features/questions/presentation/question_bank_screen.dart:107-154`.

## Solidification criteria

365-day plan generates with bounded I/O (batched, no per-day-per-topic sequential awaits), loads lazily, and scrolls virtualized at 60fps on a low-end device profile; question bank paginated; test asserts load cost independent of total bank size.
