# `PlanSummary` counts mastered "stretch" topics as new topics (and genuinely new topics as review topics)
Status: claimed by opencode-agent at 2026-10-11T21:06:25Z

**Severity:** minor
**Affected area:** Planner — `lib/features/planner/services/personal_learning_plan_service.dart` (`_generateSummary`); displayed by `lib/features/planner/presentation/widgets/plan_summary_card.dart`
**Reported by:** codebase audit

## Description

`_generateSummary` derives the plan summary's topic counts from recommendation types:

```dart
final existingTopics = recommendations.where((r) => r.recommendationType != 'stretch').length;
final newTopics = recommendations.where((r) => r.recommendationType == 'stretch').length;
```

But `_classifyRecommendation` (line 942-949) returns `'stretch'` when `state.readinessScore > 0.8` — and `readinessScore` is `0.4·accuracy + 0.2·streakNorm + 0.2·confidence + 0.2·recency` (`mastery_calculation_service.dart:128-146`). A readiness score above 0.8 means the student has **high accuracy, long streaks, high confidence and recent attempts** on that topic — i.e., a *mastered* topic, not a new one.

Consequences in the rendered plan summary (`plan_summary_card.dart:77-80`, "N new topics" / "N review topics"):

- **newTopics** counts mastered/stretch topics.
- **reviewTopics** counts everything else — including `'syllabus'` recommendations that `_addSyllabusRecommendations` (lines 500-516) adds for syllabus topics the student has **never studied** (reason literally `'New syllabus topic'`) and `'foundational'` recommendations for low-mastery topics. So genuinely new topics are reported as "review".

Compare `_buildEmptyMasteryPlan` (line 423) which correctly sets `newTopics: topicNames.length` for the all-unstudied fallback plan.

## Steps to reproduce

1. Generate a plan for a student who has high-readiness mastery records on some topics plus unstudied syllabus topics.
2. Open the plan summary card.

**Expected vs Actual**

- **Expected:** `newTopics` counts topics the student has not yet studied (`'syllabus'`, `'foundational'`), `reviewTopics` counts topics needing review/practice.
- **Actual:** `newTopics` counts high-readiness (mastered) topics; unstudied syllabus topics are counted as review topics.

## Code analysis

- `lib/features/planner/services/personal_learning_plan_service.dart:1018-1019` — the two counting lines.
- `lib/features/planner/services/personal_learning_plan_service.dart:942-949` — `_classifyRecommendation`: `if (state.readinessScore > 0.8) return 'stretch';` (stretch = high readiness = mastered).
- `lib/features/planner/services/personal_learning_plan_service.dart:500-516` — `_addSyllabusRecommendations` adds never-studied topics with `recommendationType: 'syllabus'`.
- `lib/features/planner/services/personal_learning_plan_service.dart:1029-1030` — `newTopics: newTopics, reviewTopics: existingTopics` fed into `PlanSummary`.
- `lib/features/planner/presentation/widgets/plan_summary_card.dart:77-80` — UI rendering of the misattributed counts.

## Suggested approach

Compute the counts from the semantics: e.g. `newTopics = recommendations.where((r) => r.recommendationType == 'syllabus' || r.recommendationType == 'foundational').length` (or count topics absent from mastery records), and `reviewTopics` from `'review_urgent'`/`'weakness'`/`'practice'`. Alternatively derive both counts from the daily plans' `priorityTopics` (the `uniqueTopics` set already computed at lines 1013-1017) cross-referenced with mastery state.
