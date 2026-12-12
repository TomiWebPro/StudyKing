# Low-mastery notification hardcodes English `' and N more'` suffix instead of the existing `andMoreCount` l10n key
Status: claimed by opencode-fixer at 2026-10-11T17:07:39Z

**Severity:** minor
**Affected area:** Core services — `lib/core/services/notification_service.dart` (`showLowMasteryWarning`); i18n
**Reported by:** codebase audit

## Description

`showLowMasteryWarning` builds the notification body by concatenating a hardcoded English suffix onto the localized topic list:

```dart
final topicList = weakTopics.take(3).join(', ');
final suffix = weakTopics.length > 3 ? ' and ${weakTopics.length - 3} more' : '';   // line 323
...
body: l10n.notifBodyLowMastery('$topicList$suffix'),                                // line 327
```

The `' and N more'` string is never localized, so non-English users (e.g. Spanish, where the notification title and body template are localized) see English text inside an otherwise-localized notification. The proper l10n key already exists and is generated — `andMoreCount(int count)` (`lib/l10n/app_en.arb:5906` → `"... and {count, plural, =1{1 more} other{{count} more}}"`, `lib/l10n/app_es.arb:5898` → `"... y {count, plural, ...}"`, generated at `lib/l10n/generated/app_localizations.dart:7387`) — but a grep of the whole repo shows it is **unused anywhere**. It was clearly extracted for exactly this purpose and never wired in.

Because `showNotification` passes `title`/`body` verbatim to the platform plugin (only channel metadata is localized), the hardcoded English reaches the system notification shade unchanged — the same mechanism documented in `issues/open/focus-session-complete-notification-hardcoded-english.md` (a different notification).

## Steps to reproduce

1. Set the app locale to a non-English language (e.g. `es`).
2. Trigger `showLowMasteryWarning` with more than 3 weak topics (e.g. 5).
3. Inspect the notification body.

**Expected vs Actual**

- **Expected:** body ends with a localized, pluralized suffix, e.g. Spanish `"... y 2 más"` via `l10n.andMoreCount(2)`.
- **Actual:** body ends with hardcoded English `" and 2 more"` regardless of locale.

## Code analysis

- `lib/core/services/notification_service.dart:322-327` — hardcoded `' and ${weakTopics.length - 3} more'` suffix concatenated into the localized `notifBodyLowMastery` body.
- `lib/l10n/app_en.arb:5906-5911`, `lib/l10n/app_es.arb:5898-5903`, `lib/l10n/generated/app_localizations.dart:7387` — existing, correctly pluralized `andMoreCount(int count)` key, unused.
- `lib/core/services/notification_service.dart:397` — related instance in the same file: `channelName: _l10n?.notifChannelMentor ?? 'Mentor Messages'` hardcodes an English fallback (every other channel name uses `l10n.notifChannel*` directly, e.g. lines 305, 330).
- AGENTS.md i18n convention: user-facing strings must be localized; hardcoded English in notifications is the same defect class as the open `focus-session-complete-notification-hardcoded-english.md` and `settings-backup-box-names-hardcoded-english.md` issues.

## Suggested approach

Replace the hardcoded suffix with the existing key:

```dart
final suffix = weakTopics.length > 3 ? l10n.andMoreCount(weakTopics.length - 3) : '';
body: l10n.notifBodyLowMastery('$topicList$suffix'),
```

Also replace the `'Mentor Messages'` fallback at line 397 with `l10n.notifChannelMentor` (the `_l10n` is wired via `setAppLocalizations`, and the method already returns early with `Result.failure('l10n not initialized')` elsewhere, e.g. line 321). No new ARB entries are needed — `andMoreCount` already exists in all locales that have translations.
