# Overwork nudge triggers on all-time cumulative hours, not today's hours

## Severity
High — once a student has >4 all-time study hours, the daily engagement check fires a "take a break" notification **every day**, and the body reports the all-time cumulative total mislabeled as today's study time (e.g. "You've studied 87 hours today").

## Affected area
Core services — `lib/core/services/engagement_scheduler.dart` (`getOverworkNudge`, `_sendOverworkNudges`); consumer `lib/core/services/notification_service.dart` (`showOverworkWarning`); data source `lib/core/services/study_progress_tracker.dart` (`getOverallStats`)

## Description
`EngagementScheduler.getOverworkNudge` computes the study-time signal from `StudyProgressTracker.getOverallStats(studentId)['totalStudyTimeHours']`:

```dart
final statsResult = await _tracker.getOverallStats(studentId);
if (statsResult.isSuccess) {
  final stats = statsResult.data!;
  totalHours = (stats['totalStudyTimeHours'] as num?)?.toDouble() ?? 0;
}
```

`getOverallStats` builds `totalStudyTimeHours` from **all** attempts plus **all** sessions (all-time cumulative), not today's:

```dart
final totalTimeMs = attempts.fold<int>(0, (sum, a) => sum + a.timeSpentMs);   // every attempt ever
...
sessionTimeMs += s.actualDurationMs;                                            // every session ever
final totalStudyTimeMs = totalTimeMs + sessionTimeMs;
'totalStudyTimeHours': totalStudyTimeMs / 3600000,
```

The today-only correction that follows is backwards — it only *raises* the figure, never lowers it to today's:

```dart
final todayResult = await _sessionRepository.getByDate(DateTime.now());   // today's sessions only
final sessionHours = totalMs / 3600000;
if (sessionHours > totalHours) {
  totalHours = sessionHours;
}

if (totalHours > Timeouts.overworkThresholdHours) {   // 4.0h
  ... _l10n.nudgeOverwork(hoursStr) ...               // "You have studied {hours} hours today"
}
```

Consequences:
1. **Wrong trigger:** `_runDailyChecks` runs daily (`_scheduleDailyCheck`, 9:00 AM), so any student whose all-time total exceeds 4 h gets an overwork notification every single day, even on days they studied 0 minutes.
2. **Wrong value:** the chat nudge (`nudgeOverwork`: "You have studied {hours} hours today. Consider taking a break!") and the notification body (`notifBodyOverwork`: "You've studied {hours} hours today. Remember to rest!") both display the all-time cumulative number as if it were today's — e.g. a student with 87.4 lifetime hours sees "You've studied 87 hours today" on a day they studied nothing.

The intent is clearly today's study time: the message templates say "today", the sibling `MentorWellbeingService._checkOverwork` compares *today's* minutes against the daily cap, and `SessionRepository.getTodayDurationMs()` exists for exactly this. The closed `overwork-nudge-hours-misparsed-comma-decimal.md` and open `overwork-notification-truncates-fractional-hours.md` cover formatting/parsing of the hours value only — neither addresses that the trigger/input value is all-time rather than daily.

## Steps to reproduce
1. Study for a total of more than 4 hours across several days (all-time `totalStudyTimeHours` > 4.0), then study 0 minutes today.
2. Wait for the daily engagement check (`_runDailyChecks` → `_sendNudgeNotifications` → `_sendOverworkNudges`), or trigger it via Settings → "Run daily checks now" (`runDailyChecksNow`).
3. Observe a "Take a break" notification: "You've studied 87 hours today. Remember to rest!" — on a day with zero study time. It will re-appear every day thereafter.

**Expected vs Actual**

- **Expected:** the overwork signal is computed from today's study time only (e.g. `_sessionRepository.getTodayDurationMs()` / today's sessions), so the nudge fires only when *today* exceeds `Timeouts.overworkThresholdHours` (4.0 h) and reports today's hours.
- **Actual:** the signal is `max(allTimeHours, todayHours)`, so the nudge fires daily for any student over 4 h all-time and displays the all-time total labeled as "today".

## Code analysis
- `lib/core/services/engagement_scheduler.dart:419-422` — reads all-time `stats['totalStudyTimeHours']` into `totalHours`.
- `lib/core/services/engagement_scheduler.dart:427-435` — computes today-only `sessionHours` but only uses it to raise `totalHours` (`if (sessionHours > totalHours)`), never to replace it.
- `lib/core/services/engagement_scheduler.dart:437-447` — fires `_l10n.nudgeOverwork(hoursStr)` (a "…hours today" template) on the all-time figure.
- `lib/core/services/engagement_scheduler.dart:167-171,268-289` — `_runDailyChecks`/`_sendOverworkNudges` run on the daily timer, so the false trigger recurs daily.
- `lib/core/services/study_progress_tracker.dart:84-99` — `getOverallStats` computes `totalStudyTimeHours` from all attempts + all sessions (all-time).
- `lib/core/services/notification_service.dart:245-265` — `showOverworkWarning` renders `notifBodyOverwork(hoursStudied.toInt())` ("…hours today").
- `lib/l10n/app_en.arb:4206` (`nudgeOverwork`) and `:4116` (`notifBodyOverwork`) — both templates say "today".

## Suggested approach
Compute the overwork signal from today's study time only, e.g. replace the `getOverallStats` read with `await _sessionRepository.getTodayDurationMs()` (already available and today-scoped) or sum `getByDate(DateTime.now())` sessions, and drop the `max()` fallback:

```dart
final todayMs = (await _sessionRepository.getTodayDurationMs()).data ?? 0;
final totalHours = todayMs / 3600000;
if (totalHours > Timeouts.overworkThresholdHours) { ... }
```

Keep `hoursStudied` on the `EngagementNudgeModel` as today's hours so `showOverworkWarning` renders the real daily figure. Add a unit test with a fake `StudyProgressTracker` returning large all-time `totalStudyTimeHours` and a fake `SessionRepository` whose today duration is 0 (or small), asserting `getOverworkNudge` returns an empty list.
