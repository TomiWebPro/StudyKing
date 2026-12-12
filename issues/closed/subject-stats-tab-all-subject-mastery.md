# Subject stats tab counts mastered topics across ALL subjects (progress ratio can exceed 100%)
Status: claimed by opencode-fixer at 2026-10-11T21:25:38Z

**Severity:** minor
**Affected area:** Subjects UI — `lib/features/subjects/presentation/widgets/subject_stats_tab.dart` (`_loadSyllabusProgress`)
**Reported by:** codebase audit

## Description

`_loadSyllabusProgress` computes the subject's syllabus progress as `masteredCount / totalTopics`, but the mastery states are **not filtered to the subject's topics**:

```dart
final masteryResult = await masteryRepo.getAllMasteryStates(studentId);
final states = masteryResult.data ?? [];

final subjectMasteryStates = states.where((s) => s.topicId.isNotEmpty).toList();
final masteredCount = subjectMasteryStates
    .where((s) => s.masteryLevel.index >= MasteryLevel.proficient.index)
    .length;

return _SyllabusProgressData(totalTopics: allTopics.length, masteredCount: masteredCount);
```

`totalTopics` is the count of the **current subject's** topics (`topicRepo.getBySubject(widget.subjectId)`), while `masteredCount` counts proficient topics from **every** subject in the mastery graph. With topics mastered in other subjects, `masteredCount > totalTopics` and the displayed progress exceeds 100%.

## Steps to reproduce

1. In subject A, master (reach proficient) at least one topic.
2. Open the stats tab of subject B, which has fewer topics than the total mastered count and none mastered itself.
3. Observe the syllabus progress indicator.

**Expected vs Actual**

- **Expected:** `masteredCount` only counts topics belonging to `widget.subjectId` (e.g. via the subject's topic list or a subject-scoped mastery query), so progress stays in 0–100%.
- **Actual:** progress can exceed 100% (and shows mastered topics from unrelated subjects).

## Code analysis

- `lib/features/subjects/presentation/widgets/subject_stats_tab.dart:72` — `getAllMasteryStates(studentId)` returns mastery for all subjects.
- `lib/features/subjects/presentation/widgets/subject_stats_tab.dart:78-82` — `states.where((s) => s.topicId.isNotEmpty)` filters only on non-empty topicId, never on the subject's topic set or `widget.subjectId`.
- `lib/features/subjects/presentation/widgets/subject_stats_tab.dart:63-64` — `allTopics` (the denominator) is correctly subject-scoped via `getBySubject(widget.subjectId)`, creating the numerator/denominator mismatch.

## Suggested approach

Intersect the mastery states with the subject's topic IDs before counting, e.g. `final subjectTopicIds = allTopics.map((t) => t.id).toSet();` then `states.where((s) => subjectTopicIds.contains(s.topicId))`. Add a widget/unit test with mastered topics in two subjects asserting the per-subject progress never exceeds 1.0.
