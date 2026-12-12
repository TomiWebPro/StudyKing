# Badge names and descriptions are hardcoded English
Status: claimed by opencode-agent at 2026-10-12T11:17:04Z

## Severity
Low — badge names ("First Step", "Century Club", …) and descriptions ("Answered your first question!", …) are hardcoded English, rendered verbatim in the badges card and injected into localized push notifications, violating the i18n requirement that user-facing strings be localized.

## Affected area
Dashboard badges — `lib/features/dashboard/data/models/badge_model.dart` (`BadgeDefinitions.all`); rendered in `lib/features/dashboard/presentation/widgets/badges_card.dart`; notified via `lib/core/services/badge_service.dart` + `lib/core/services/notification_service.dart`.

## Description
`BadgeDefinitions.all` defines all built-in badges with English-only `name` and `description`:

```dart
BadgeDefinition(
  id: 'first_attempt',
  name: 'First Step',
  description: 'Answered your first question!',
  …
)
```

These strings reach the user in two places:
1. `badges_card.dart:60` renders `Text(badge.name)` directly — the badges screen shows English names in every locale (descriptions are likewise displayed from the model).
2. `badge_service.dart:75-79` passes `definition.name` / `definition.description` into `NotificationService.showBadgeUnlocked`, which interpolates them into the localized body `l10n.notificationBadgeUnlockedBody(badgeName, badgeDescription)` — so the notification template is localized but its content is English.

This is the same class as the open hardcoded-English issues (`planner-hardcoded-user-facing-english`, `settings-backup-box-names-hardcoded-english`, etc.), applied to badge content.

## Steps to reproduce
1. Set the device language to a non-English locale.
2. Unlock a badge (e.g. answer the first question → "First Step").
3. Observe: the badges card shows "First Step" / "Answered your first question!" and the unlocked-badge notification body contains the English name/description, while only the surrounding template words are localized.

**Expected vs Actual**

- **Expected:** badge names/descriptions are localized (l10n keys per badge, resolved via `AppLocalizations` at render/notification time).
- **Actual:** hardcoded English names/descriptions are shown to every user regardless of locale.

## Code analysis
- `lib/features/dashboard/data/models/badge_model.dart:64+` — `BadgeDefinitions.all` with hardcoded English `name`/`description` for every built-in badge.
- `lib/features/dashboard/presentation/widgets/badges_card.dart:60` — `Text(badge.name)` renders the raw English name.
- `lib/core/services/badge_service.dart:75-79` — passes `definition.name`/`definition.description` to the notification service.
- `lib/core/services/notification_service.dart:339-352` — `showBadgeUnlocked` interpolates the English strings into `l10n.notificationBadgeUnlockedBody(badgeName, badgeDescription)`.
- `lib/features/dashboard/data/models/badge_model.dart` (`fromJson`) — stored badges round-trip the English strings, so any fix must also handle legacy persisted rows (fallback to English when no l10n key matches).

## Suggested approach
Introduce l10n keys for each built-in badge name/description (or a `badgeName(id, locale)` / `badgeDescription(id, locale)` lookup keyed by `badge.id`), and resolve them at render time in `badges_card.dart` and in `badge_service.dart` before building the notification. Keep the English strings as the persisted canonical value and fall back to them when a translation is missing, so existing Hive rows still display. Add a widget test under a non-English locale asserting the badges card shows localized names.
