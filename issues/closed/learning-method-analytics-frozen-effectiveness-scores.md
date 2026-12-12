# Learning-method analytics: effectiveness scores freeze after the first observation (pseudo-count derived from the score)

**Severity:** minor
**Affected area:** Core services — `lib/core/services/learning_method_analytics_service.dart` (`recordBlockTypeEngagement`, `recordVisualPreference`, `recordSpacedRepetitionEffectiveness`)
**Reported by:** codebase audit

## Description

All three recording methods maintain a running average with the incremental-mean
formula `newScore = (currentScore * count + x) / (count + 1)`, which is only
correct when `count` is the **true number of prior observations**. Instead, the
count is fabricated from the score itself:

```dart
final currentScore = scores[blockType] ?? 0.0;
final count = (currentScore * 100).round();            // line 46 — NOT an observation count
final newScore = ((currentScore * count) + quizScore) / (count + 1);  // line 47
```

After the first observation, `count` equals the score magnitude (a score of
0.8 → count 80), so every subsequent observation is weighted `1/81` instead of
`1/2`. The running average is therefore pinned near its first value and barely
moves no matter what the student scores later.

Numerically verified (same formula): observations `0.8, 0.4, 0.4` produce
`0.790` instead of the correct running average `0.533`.

The same bug is repeated in:
- `recordVisualPreference` (lines 105-106, key `visual_slides`/`visual_text`)
- `recordSpacedRepetitionEffectiveness` (lines 135-136, key `sr_adherence`)

The existing test suite never records a second observation on the same key
(`test/core/services/learning_method_analytics_service_test.dart` records each
`blockType`/visual key exactly once), so the frozen average is invisible to the
suite.

## Steps to reproduce

1. Call `recordBlockTypeEngagement(studentId: 's1', blockType: 'quiz', quizScore: 0.8)`.
2. Call it again with the same `blockType: 'quiz'` and `quizScore: 0.4`.
3. Read back `getPreference('s1').methodEffectivenessScores['quiz']`.

**Expected vs Actual**

- **Expected:** `0.6` (true mean of 0.8 and 0.4); the score should track
  recent performance so `preferredBlockType` / `prefersVisualExplanations` /
  `spacedRepetitionEffectiveness` reflect current learning.
- **Actual:** `≈0.795` — the score is frozen near the first observation; a
  student who scored 0.8 once and 0.4 ever after is still reported as ~0.79.

## Code analysis

- `lib/core/services/learning_method_analytics_service.dart:44-48` —
  `recordBlockTypeEngagement`: pseudo-count at line 46, incremental mean at 47.
- `lib/core/services/learning_method_analytics_service.dart:103-107` —
  `recordVisualPreference`: identical pattern (lines 105-106).
- `lib/core/services/learning_method_analytics_service.dart:133-137` —
  `recordSpacedRepetitionEffectiveness`: identical pattern (lines 135-136).
- `test/core/services/learning_method_analytics_service_test.dart:48-76` —
  tests only ever record each key once, so a second observation (the only path
  that exercises the buggy count) is never tested.
- Consumers of the frozen values: `getLearningInsights` (lines 149-165) exposes
  `methodScores`, `prefersVisual` and `srEffectiveness`, which feed mentor/tutor
  personalization.

## Suggested approach

Store the true observation count per key (e.g. a parallel
`Map<String, int> methodObservationCounts` on `LearningPreference`, or a small
`(score, count)` record per key) and use that count in the incremental mean:
`newScore = (currentScore * count + x) / (count + 1)`. Add a regression test
that records the same key twice with different scores and asserts the true mean.
