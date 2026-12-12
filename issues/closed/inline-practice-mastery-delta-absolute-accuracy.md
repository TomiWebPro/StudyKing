# Inline-practice "mastery delta" shows absolute accuracy, not the change

## Severity
Medium — misleading per-topic "+X%" deltas on the Focus Mode practice summary

## Affected area
Focus mode — `lib/features/focus_mode/presentation/focus_timer_screen.dart` (`_onInlinePracticeComplete`); rendering: `lib/core/widgets/practice_performance_card.dart`

## Description
`_onInlinePracticeComplete` computes per-topic mastery changes as:

```dart
final beforeValue = _masteryBeforeValues[tid] ?? 0.0;
final afterValue = topic.accuracy;
masteryChanges[tid] = afterValue - beforeValue;
```

But `_masteryBeforeValues` is only ever populated by `_captureMasteryBefore()`, whose **sole caller is `_startFocus()`** (the timed focus session path). Inline practice (`_startInlinePractice` / `_startAllSubjectsInlinePractice`) never captures a before-snapshot, so `_masteryBeforeValues` is empty (or holds stale values from an earlier timed session in the same app run). Consequently `beforeValue` defaults to `0.0` and `masteryChanges[tid]` equals the topic's **absolute accuracy** (0–1), not the delta.

`PracticePerformanceCard` renders these as `'+${formatDecimal(delta * 100 …)}%'` — so a weak topic sitting at 50% accuracy that did not improve (or even got worse) is displayed as `topic: +50.0%` in green.

## Steps to reproduce
1. From the Focus Mode tab, start an inline practice session (not a timed focus session) on a subject with a weak topic (~50% accuracy).
2. Complete the practice without improving the topic.
3. Open the session summary card ("Mastery delta" section).

**Expected vs Actual**

- **Expected:** the topic shows its real change (≈ `+0.0%` if unchanged, negative if worse).
- **Actual:** the topic shows `+50.0%` — its absolute accuracy presented as an improvement.

## Code analysis
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1054-1062` — `beforeValue = _masteryBeforeValues[tid] ?? 0.0` with no before-snapshot for inline practice.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:387-389` — `_captureMasteryBefore()` is called only inside `_startFocus()` (guarded by `_sessionType != FocusSessionType.freeFocus`).
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1013-1028` — `_startInlinePractice`/`_startAllSubjectsInlinePractice` set `_inlinePracticeActive` but never capture before-values.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:58,404-414` — `_masteryBeforeValues` declaration and its only writer.
- `lib/core/widgets/practice_performance_card.dart:93-104` — renders `delta * 100` with a `+` sign and green color for `delta >= 0`.

## Suggested approach
Capture a pre-practice accuracy snapshot when inline practice starts (call `_captureMasteryBefore()` from `_startInlinePractice`/`_startAllSubjectsInlinePractice`, or capture lazily in `_onInlinePracticeComplete` before recording is not possible — so capture at start), and clear the snapshot after the summary is computed. Add a unit test: seed a topic at 0.5 accuracy, run inline practice that leaves accuracy unchanged, and assert `masteryChanges[topicId]` is ≈ 0.0 (not 0.5).
