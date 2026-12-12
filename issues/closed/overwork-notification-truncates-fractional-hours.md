# Overwork notification truncates fractional study hours (4.5h renders as "4 hours")
Status: claimed by ling-agent at 2026-10-11T16:37:28Z

**Severity:** minor
**Affected area:** Core services — `lib/core/services/notification_service.dart` (`showOverworkWarning`); producer: `lib/core/services/engagement_scheduler.dart` (`_sendOverworkNudges`)
**Related:** closed `overwork-nudge-hours-misparsed-comma-decimal.md` (fixed the 100× comma-decimal inflation via commit df2cc9f; the `.toInt()` truncation below was noted in that issue but left unfixed)

## Description

`NotificationService.showOverworkWarning` receives the raw `double hoursStudied` (correctly carried on `EngagementNudgeModel.hoursStudied` since the df2cc9f fix) but discards the fractional part before rendering:

```dart
body: l10n.notifBodyOverwork(hoursStudied.toInt()),   // line 255
```

The overwork threshold is `Timeouts.overworkThresholdHours = 4.0` (`lib/core/constants/timeouts.dart:63`), so a student who studies **4.5 hours** trips the nudge, the scheduler passes `hoursStudied: 4.5` (`engagement_scheduler.dart:280`), and the take-a-break notification body renders **"You've studied 4 hours today"** — silently dropping up to 59 minutes.

The l10n template itself forces the loss: `notifBodyOverwork(int hours)` (`lib/l10n/app_en.arb:4116`, generated `app_localizations.dart:5307`) only accepts an `int`, so the decimal can never be displayed.

## Steps to reproduce

1. Set the app to any locale.
2. Accumulate 4.5 h of study time today (above the 4.0 h overwork threshold).
3. Trigger the daily engagement check (`EngagementScheduler.runDailyChecksNow()` → `_sendNudgeNotifications` → `_sendOverworkNudges`).

**Expected vs Actual**

- **Expected:** notification body states the real value, e.g. "4.5 hours" (locale-formatted).
- **Actual:** `4.5.toInt() == 4`, so the notification claims "4 hours". The same defect applies to any fractional hour (4.25 → 4, 5.75 → 5).

## Code analysis

- `lib/core/services/notification_service.dart:245-265` — `showOverworkWarning`; the truncating `.toInt()` at **line 255**.
- `lib/core/services/engagement_scheduler.dart:278-281` — passes the correct raw `nudge.hoursStudied ?? 0.0` (post-df2cc9f), so the value is right until this method drops the fraction.
- `lib/core/constants/timeouts.dart:63` — `overworkThresholdHours = 4.0` (fractional values above the integer part are common).
- `lib/l10n/app_en.arb:4116` — `"notifBodyOverwork": "You've studied {hours,plural,=1{1 hour} other{{hours} hours}} today. Remember to rest!"` with `@notifBodyOverwork` placeholder typed `int`.
- The truncation is invisible to the suite: `test/core/services/notification_service_test.dart:122-131` only exercises `hoursStudied: 5.0` (whole), and `test/core/services/engagement_scheduler_test.dart` asserts the fake receives `4.5` but never runs the real `NotificationService` body-building path.
- AGENTS.md i18n convention: user-facing numeric displays must use the locale-aware helpers (`formatDecimal`/`formatPercent`), and the closed issue's own suggested approach said "Only format for display inside nudgeOverwork/notifBodyOverwork" — which is still impossible because the placeholder is typed `int`.

## Suggested approach

Change the `notifBodyOverwork` ARB placeholder to a `String` (e.g. `{hours}` without the `int` type), regenerate l10n, and pass `formatDecimal(hoursStudied, l10n.localeName, minFractionDigits: 1, maxFractionDigits: 1)` from `showOverworkWarning` — mirroring how `getOverworkNudge` already formats `nudgeOverwork(hoursStr)` (`engagement_scheduler.dart:439,444`). Add a unit test asserting a 4.5-hour day renders "4.5" (not "4") in the notification body for both `en` and `es` locales.
