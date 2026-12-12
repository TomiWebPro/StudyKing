# SyllabusProgressCard counts mastery from ALL subjects against this subject's topic total (progress > 100%)

## Severity
High — the syllabus progress card shows wrong data (e.g. "Mastered 13 / 5", 260%, progress bar out of range) in two screens; same defect class as the open `subject-stats-tab-all-subject-mastery.md` but in a different feature/file and untracked.

## Affected area
Planner + Dashboard — `lib/features/planner/presentation/widgets/syllabus_progress_card.dart` (`_loadProgress`, `_buildContent`). Used by `lib/features/planner/presentation/widgets/subject_progress_tabs.dart:68` **and** `lib/features/dashboard/presentation/dashboard_screen.dart:572`.

## Description
`_loadProgress` (lines 45-58) fetches `totalTopics` from `topicRepo.getBySubject(goal.subjectId)` — **this subject only** — but fetches `masteryStates` from `masteryRepo.getAllMasteryStates(studentId)` — **all subjects**. `_buildContent` (lines 90-98) then filters with `masteryStates.where((s) => s.topicId.isNotEmpty)`, which only checks that `topicId` is non-empty; it **never intersects with the subject's topic IDs**. So `masteredCount` counts proficient topics from every subject while `totalTopics` is only this subject's:

```dart
final subjectMasteryStates = masteryStates.where((s) => s.topicId.isNotEmpty).toList();
final masteredCount = subjectMasteryStates
    .where((s) => s.masteryLevel.index >= MasteryLevel.proficient.index)
    .length;
final progress = totalTopics > 0 ? masteredCount / totalTopics : 0.0;
```

`progress` can therefore exceed `1.0` (e.g. 13 mastered across all subjects / 5 topics in this subject = 2.6 → `formatPercent(progress * 100)` renders "260%"), and `LinearProgressIndicator(value: progress)` (line 144) receives a value > 1.0, rendering out of range. The correct pattern already exists in `dashboard_data_providers.dart:461-463` (`allMastery.where((m) => topicIds.contains(m.topicId))`).

## Steps to reproduce
1. Have two+ subjects, each with topics and mastery states (some proficient).
2. Open the Dashboard (SyllabusProgressCard at `dashboard_screen.dart:572`) or Planner → a subject's progress tab (`subject_progress_tabs.dart:68`).
3. Observe the "Mastered X / Y" count and progress percentage.

**Expected vs Actual**

- **Expected:** `masteredCount` counts only this subject's proficient topics; `progress` is 0.0–1.0.
- **Actual:** `masteredCount` counts proficient topics from every subject; `progress` can exceed 1.0 (e.g. "Mastered 13 / 5", 260%) and the progress bar renders out of range.

## Code analysis
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:48-50` — `totalTopics` from `getBySubject(goal.subjectId)` (this subject only).
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:54` — `masteryStates` from `getAllMasteryStates(studentId)` (all subjects).
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:92` — `where((s) => s.topicId.isNotEmpty)` is a no-op filter that never scopes to the subject's topics.
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:94-98` — `masteredCount / totalTopics` mixes all-subject numerator with single-subject denominator.
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:144` — `LinearProgressIndicator(value: progress)` gets a value > 1.0.
- `lib/features/dashboard/providers/dashboard_data_providers.dart:461-463` — the correct subject-scoping pattern (`topicIds.contains(m.topicId)`).
- Open issue `issues/open/subject-stats-tab-all-subject-mastery.md` — the identical defect in `subject_stats_tab.dart` (subjects feature); this is the same class in the planner feature's `syllabus_progress_card.dart`, untracked.

## Suggested approach
In `_loadProgress`, build the subject's topic-id set and filter the mastery states to it before returning, mirroring `dashboard_data_providers.dart:461-463`:
```dart
final topicIds = allTopics.map((t) => t.id).toSet();
final states = (masteryResult.data ?? [])
    .where((m) => topicIds.contains(m.topicId))
    .toList();
```
Then `_buildContent`'s `masteredCount` is naturally scoped to the subject and `progress` stays in 0.0–1.0. Add a unit test with a fake mastery repo returning states for multiple subjects, asserting `progress <= 1.0` and `masteredCount` only counts this subject's topics.
