# Overwork nudge notification shows hours 10× too large in comma-decimal locales

## Severity
Medium — wrong data in a user-facing notification for `es`-locale users

## Affected area
Core services — `lib/core/services/engagement_scheduler.dart` (`_sendOverworkNudges`); consumer: `lib/core/services/notification_service.dart` (`showOverworkWarning`)

## Description
`EngagementScheduler._sendOverworkNudges` reconstructs the studied-hours number by **parsing the already-localized nudge message** with an English-centric regex:

```dart
hoursStudied: double.tryParse(
        nudge.message.replaceAll(RegExp(r'[^0-9.]'), '')) ??
    0,
```

The message was built by `getOverworkNudge` as `_l10n.nudgeOverwork(hoursStr)` where `hoursStr = formatDecimal(totalHours, localeName, minFractionDigits: 1, maxFractionDigits: 1)`. In comma-decimal locales (`es`), `formatDecimal(4.5, 'es')` produces `"4,5"`, so the message reads `Ha estudiado 4,5 horas hoy. …`. The regex strips everything except digits and **periods** — the decimal **comma is deleted**, concatenating the digits: `"4,5"` → `"45"` → `double.tryParse("45") == 45.0`.

`showOverworkWarning` then renders `l10n.notifBodyOverwork(hoursStudied.toInt())`, so a student who studied **4.5 hours** receives a notification claiming they studied **45 hours**.

## Steps to reproduce
1. Set the app language to Spanish (`es`) (Profile → language).
2. Accumulate > 4 h of study time today (e.g. 4.25 h) so `totalHours > Timeouts.overworkThresholdHours` (4.0).
3. Wait for the daily engagement check (`_runDailyChecks` → `_sendNudgeNotifications` → `_sendOverworkNudges`), or call `EngagementScheduler.runDailyChecksNow()`.

**Expected vs Actual**

- **Expected:** notification body states the real value (e.g. "4,5 horas" / 4 hours).
- **Actual:** the comma is dropped during re-parsing; the notification claims 425 hours (for 4.25 h) — a 100× inflation. English (`en`) locale is unaffected because it uses a period decimal separator.

## Code analysis
- `lib/core/services/engagement_scheduler.dart:280-283` — `double.tryParse(nudge.message.replaceAll(RegExp(r'[^0-9.]'), ''))` re-parses a localized string; comma-decimal separators are stripped, not normalized.
- `lib/core/services/engagement_scheduler.dart:440-446` — `hoursStr` is produced with the locale-aware `formatDecimal(totalHours, localeName, …)` and embedded in `_l10n.nudgeOverwork(hoursStr)`.
- `lib/l10n/generated/app_localizations_es.dart:3216` — `nudgeOverwork` interpolates the (comma-formatted) hours into the Spanish message.
- `lib/core/services/notification_service.dart:255` — `notifBodyOverwork(hoursStudied.toInt())` renders the mis-parsed value.
- AGENTS.md i18n convention: numbers must never be round-tripped through display strings; keep the raw numeric value and format only at the display site.

## Suggested approach
Stop parsing the message. Have `getOverworkNudge` return the raw `double hours` alongside (or instead of) the formatted message — e.g. add a `double hoursStudied` field to `EngagementNudgeModel` or return a small typed result from `getOverworkNudge` — and pass that raw value straight to `showOverworkWarning(hoursStudied: hours)`. Only format for display inside `nudgeOverwork`/`notifBodyOverwork`. Add a unit test with `lookupAppLocalizations(const Locale('es'))` asserting that a 4.5-hour day produces `hoursStudied == 4.5` (not 45).
