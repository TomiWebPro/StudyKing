# Session history total/average time drops sub-minute sessions
Status: claimed by ling-agent at 2026-10-11T13:17:37Z

## Severity
Low — understated "Total time"/"Average" stats for short sessions

## Affected area
Sessions — `lib/features/sessions/presentation/session_history_screen.dart` (`_formatTimeMinutes`, `build`)

## Description
The summary stats truncate each session's duration to whole minutes **before** summing:

```dart
int _formatTimeMinutes(Duration duration) {
  return duration.inMinutes;   // truncates
}
...
final totalMinutes = _filteredSessions.fold<int>(
  0,
  (sum, s) => sum + _formatTimeMinutes(s.actualDuration),
);
```

"Total time" renders `Duration(minutes: totalMinutes)` and "Average" renders `Duration(minutes: totalMinutes ~/ count)`. Any session shorter than a minute contributes **0** to both.

## Steps to reproduce
1. Create three manual sessions of 40 seconds each (Session history → add manual session).
2. Look at the summary stats above the list.

**Expected vs Actual**

- **Expected:** Total time ≈ 2 min; Average ≈ 40 s (120 s total / 3).
- **Actual:** Total time: 0 min; Average: 0 min — each 40 s session truncates to 0 min, so the fold sums to 0.

## Code analysis
- `lib/features/sessions/presentation/session_history_screen.dart:309-311` — `_formatTimeMinutes` returns `duration.inMinutes` (truncation).
- `lib/features/sessions/presentation/session_history_screen.dart:318-321` — the fold sums the truncated per-session values.
- `lib/features/sessions/presentation/session_history_screen.dart:415` — Total time rendered from the truncated sum.
- `lib/features/sessions/presentation/session_history_screen.dart:419-421` — Average rendered as `totalMinutes ~/ count` (a second truncation on top).

## Suggested approach
Sum milliseconds first, then convert once:

```dart
final totalMs = _filteredSessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
// Total: formatDurationFromContext(context, Duration(milliseconds: totalMs))
// Average: Duration(milliseconds: count > 0 ? totalMs ~/ count : 0)
```

Add a unit/widget test with three 40-second sessions asserting the total is ≈ 2 min (not 0 min).
