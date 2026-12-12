# `ExamSessionService` difficulty quotas overflow silently drops the trailing category

Status: claimed by issue-fixer-tomi at 2026-10-14T02:02:23Z
## Severity
Medium-High — when the requested per-difficulty quotas sum to more than
`questionCount`, the final truncation removes the **last-added**
category entirely (typically `hard`), so an explicitly requested
difficulty never appears in the exam.

## Affected area
`lib/features/practice/services/exam_session_service.dart:198-211`

## Description
When `easyCount`/`mediumCount`/`hardCount` are set, the selection adds
each bucket up to its quota, then truncates to `questionCount`:

```dart
final selected = <Question>[];
selected.addAll(easy.take(config.easyCount ?? 0));    // e.g. 5
selected.addAll(medium.take(config.mediumCount ?? 0)); // e.g. 5
selected.addAll(hard.take(config.hardCount ?? 0));     // e.g. 5 → 15 total
if (selected.length < config.questionCount) { ...backfill... }
return selected.take(config.questionCount).toList();   // first 10
```

The backfill at `:203-209` only runs when `selected.length <
questionCount`, so it never fires in the overflow case. The final
`take(config.questionCount)` (`:211`) keeps the **first**
`questionCount` items, which are all easy + medium — every hard question
is dropped.

## Steps to reproduce
1. Build a pool with ≥5 questions at difficulty 1 (easy), 2 (medium)
   and 3 (hard).
2. Call the selection with `ExamConfig(questionCount: 10, easyCount: 5,
   mediumCount: 5, hardCount: 5)`.

**Expected vs Actual**

- **Expected:** the exam honors the requested distribution within the
  budget (e.g. a proportional 3/3/4 or a capped mix so every requested
  difficulty appears).
- **Actual:** the exam contains 5 easy + 5 medium + **0 hard** — the
  hard category the user explicitly asked for is silently dropped.

## Code analysis
- `lib/features/practice/services/exam_session_service.dart:198-201` —
  adds each bucket up to its full quota with no overall cap.
- `lib/features/practice/services/exam_session_service.dart:203-209` —
  backfill is skipped because `selected.length (15) >= questionCount
  (10)`.
- `lib/features/practice/services/exam_session_service.dart:211` —
  `take(questionCount)` truncates the trailing `hard` bucket to zero.
- UI-reachable: the exam setup screen shows "Total selected: 15 / 10" in
  error color (`exam_session_screen.dart:661-666`) but the Start button
  stays enabled (`exam_session_screen.dart:590-591` disables only on
  `_questions.isEmpty`).

Distinct from the closed `exam-session-difficulty-buckets-misaligned-with-1-3-scale.md`
(which fixed the bucket *boundaries*); this is the overflow truncation.

## Suggested approach
Cap each bucket so the requested distribution fits within
`questionCount` — e.g. scale quotas proportionally
(`count * questionCount ~/ totalRequested`) or clip the largest buckets
first — and only then backfill from the remaining pool. Add a unit test
asserting that with `questionCount: 10` and `easyCount/mediumCount/
hardCount = 5/5/5` the result contains at least one hard question.
