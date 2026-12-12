# Adherence summary inflates `bestStreak` by adding the current streak on top of it

## Severity
Medium — the "best streak" stat is wrong (e.g. a 4-day current streak with a 4-day historical best reports `bestStreak = 8`).

## Affected area
Planner — `lib/features/planner/providers/adherence_providers.dart` (adherence summary computation).

## Description
The summary computes `currentStreak` and `bestStreak` in two loops that share `tempStreak` without resetting it:

```dart
int currentStreak = 0;
int bestStreak = 0;
int tempStreak = 0;
...
for (final record in sortedByDate.reversed) {   // loop 1: current streak
  ...
  currentStreak++;
  tempStreak = currentStreak;                   // :61, :64 — leaves tempStreak == currentStreak
  ...
}
for (final record in sortedByDate) {            // loop 2: best streak
  if (record.adherenceScore >= 0.5) {
    tempStreak++;                               // :75 — starts from currentStreak, not 0
    if (tempStreak > bestStreak) bestStreak = tempStreak;
  } else {
    tempStreak = 0;
  }
}
```

Loop 1 leaves `tempStreak == currentStreak`. Loop 2 never resets `tempStreak` to `0` before starting, so every streak it measures is inflated by `currentStreak`. Example: a 4-day current streak with a 4-day historical best reports `bestStreak = 8`; a perfect 5-day history with a 5-day current streak reports `bestStreak = 10`. The fix is `tempStreak = 0;` immediately before loop 2 (line 73).

## Steps to reproduce
1. Have adherence records with a historical best streak of N days and a current streak of M days.
2. Open the planner adherence summary.

**Expected vs Actual**

- **Expected:** `bestStreak` equals the longest historical streak (independent of the current streak).
- **Actual:** `bestStreak` is inflated by the current streak (e.g. N=4, M=4 → 8).

## Code analysis
- `lib/features/planner/providers/adherence_providers.dart:51-53` — `currentStreak`, `bestStreak`, `tempStreak` all start at 0.
- `lib/features/planner/providers/adherence_providers.dart:56-71` — loop 1 sets `tempStreak = currentStreak` (lines 61, 64).
- `lib/features/planner/providers/adherence_providers.dart:73-82` — loop 2 does `tempStreak++` from the leftover value instead of from 0.

## Suggested approach
Reset the working counter before the best-streak loop:
```dart
tempStreak = 0;
for (final record in sortedByDate) { ... }
```
Add a unit test with a known history (e.g. a 4-day historical best and a 4-day current streak) asserting `bestStreak == 4` (not 8).
