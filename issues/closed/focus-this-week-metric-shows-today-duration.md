# Focus screen "This week" metric actually shows today's focus time

## Severity
Medium — wrong metric displayed on the Focus Mode screen

## Affected area
Focus mode — `lib/features/focus_mode/presentation/focus_timer_screen.dart` (`_loadStats`); rendering: `lib/features/focus_mode/presentation/widgets/session_summary_card.dart`

## Description
`FocusTimerScreen._loadStats` populates the weekly metric from **today's** duration:

```dart
final weeklyResult = await _service.getTodayDurationMs();
...
setState(() {
  _todayStats = stats;
  _weeklyMs = weekly;   // ← today's ms, not the week's
  ...
});
```

`StudyTimerService.getTodayDurationMs()` → `SessionRepository.getTodayDurationMs()` → `getByDate(now)`, which sums `actualDurationMs` of **today's sessions only**. The value is stored in `_weeklyMs` and rendered by `SessionSummaryCard` with the label `l10n.thisWeek`.

`SessionRepository.getWeeklyDurationMs()` (last-7-days sum) exists but is never called anywhere in `lib/`.

## Steps to reproduce
1. Study 30 minutes today.
2. Study 6 hours earlier in the same week (before today).
3. Open the Focus Mode tab.

**Expected vs Actual**

- **Expected:** "This week: 6 h 30 min" (sum over the last 7 days).
- **Actual:** "This week: 30 min" — only today's time is shown.
- (Related: the Dashboard's copy of `SessionSummaryCard` never passes `weeklyMs`, so it permanently shows "This week: 0 min".)

## Code analysis
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:317` — `final weeklyResult = await _service.getTodayDurationMs();` feeds the weekly slot.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:320,325` — `weekly = weeklyResult.data ?? 0; … _weeklyMs = weekly;`.
- `lib/features/focus_mode/presentation/widgets/session_summary_card.dart:77-79` — `formatDurationFromContext(context, Duration(milliseconds: weeklyMs))` with `label: l10n.thisWeek`.
- `lib/features/sessions/services/study_timer_service.dart:264-276` — `getTodayDurationMs` delegates to `SessionRepository.getTodayDurationMs()`.
- `lib/core/data/repositories/session_repository.dart:108-112` — `getTodayDurationMs` folds `getByDate(_clock.now())` (today only); `getWeeklyDurationMs` (lines 162-171, last-7-days fold) is the correct query and is unused.

## Suggested approach
In `_loadStats`, use a weekly query: add `StudyTimerService.getWeeklyDurationMs()` (delegating to the existing `SessionRepository.getWeeklyDurationMs()`) and assign its result to `_weeklyMs`. Also pass `weeklyMs` from the Dashboard's `SessionSummaryCard` usage (`dashboard_screen.dart:255-273`) so the dashboard card stops showing "This week: 0 min". Add a unit test seeding sessions today and 3 days ago asserting the weekly metric sums both.
