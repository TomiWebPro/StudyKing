# Wellbeing nudge per-day cap never applies with default settings

## Severity
Medium — the `_maxNudgesPerDay` (5) throttle is skipped for every default-configured user, so late-night / revision / streak / inactivity nudges are created unbounded on every mentor chat message and scheduler run.

## Affected area
Mentor — `lib/features/mentor/services/mentor_wellbeing_service.dart` (`_checkWellbeingInner`).

## Description
The daily nudge cap is nested inside a `dailyCap > 0` guard:

```dart
final dailyCap = SettingsService.getDailyCapMinutes();

if (dailyCap > 0) {
  final todayNudgesResult = await _nudgeRepo.getTodayCount(_studentId);
  final todayNudges = todayNudgesResult.data ?? 0;
  if (todayNudges >= _maxNudgesPerDay) return messages;
}
```

`SettingsService.getDailyCapMinutes()` returns **0** by default (`lib/core/services/settings_service.dart:9-18` — `defaultValue: 0`). So for any user who has not explicitly set a daily study-time limit, the `_maxNudgesPerDay` check at line 44 never executes. `_checkLateNight`, `_checkRevisionNeeded`, and `_checkStreak` then create a new `EngagementNudgeModel` row and chat message on **every** invocation when their condition holds (late-night session today, ≥3 at-risk questions, streak/inactivity conditions). `checkWellbeingAndGenerateNudges()` is called at the end of every mentor chat message (`mentor_screen.dart:448`, appending each returned nudge as an assistant message) and on a schedule (`engagement_scheduler.dart:180`), so the default experience is unbounded nudge spam plus unbounded nudge rows.

The only check that *should* be gated on `dailyCap` is `_checkOverwork` (it compares study minutes against the cap) — and it correctly keeps its own `dailyCap <= 0` guard at line 55. The throttle is a separate concern and must not depend on the study-time cap being configured. The existing tests mask this: the "nudge cap limit" group only sets `dailyCapMinutes = 60` (`mentor_wellbeing_service_test.dart`), so the default-config path is never exercised against the cap.

## Steps to reproduce
1. Use default settings (no daily study cap configured → `getDailyCapMinutes() == 0`).
2. Ensure a late-night session exists today (start time hour ≥ `lateNightHour`) and/or ≥3 at-risk questions exist.
3. Open the Mentor and send several chat messages in a row.
4. Observe: a new late-night/revision nudge message is appended on **every** message (and a new `EngagementNudgeModel` row is created each time), even though the day already produced 5+ nudges.

**Expected vs Actual**

- **Expected:** the `getTodayCount >= _maxNudgesPerDay` throttle runs regardless of `dailyCap`, so at most 5 wellbeing nudges are created per day.
- **Actual:** with the default `dailyCap == 0` the throttle is skipped entirely; nudges are created without limit.

## Code analysis
- `lib/features/mentor/services/mentor_wellbeing_service.dart:41-45` — throttle nested inside `if (dailyCap > 0)`.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:12` — `_maxNudgesPerDay = 5` (the intended global daily limit).
- `lib/features/mentor/services/mentor_wellbeing_service.dart:67-97, 99-153` — `_checkLateNight` / `_checkRevisionNeeded` / `_checkStreak` create a nudge row + message on every call when their condition holds, with no per-type dedup — the cap at line 44 is the only thing intended to stop repeats.
- `lib/core/services/settings_service.dart:9-18` — `getDailyCapMinutes()` defaults to `0`.
- `lib/features/mentor/presentation/mentor_screen.dart:448-466` — nudges appended as chat messages on every send.
- `lib/core/services/engagement_scheduler.dart:180` — scheduled invocation.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:54-55` — `_checkOverwork` correctly keeps its own `dailyCap` gate, showing the study-cap gate belongs only there.

## Suggested approach
Move the throttle out of the `dailyCap > 0` block so it always runs:
```dart
final todayNudgesResult = await _nudgeRepo.getTodayCount(_studentId);
final todayNudges = todayNudgesResult.data ?? 0;
if (todayNudges >= _maxNudgesPerDay) return messages;

await _checkOverwork(todayMinutes, dailyCap, messages);
...
```
Add a unit test: with `getDailyCapMinutes() == 0` (default) and a nudge repo whose `getTodayCount` returns `>= _maxNudgesPerDay`, `checkWellbeingAndGenerateNudges` returns an empty list and creates no nudges.
