# Profile screen error text stays in the old language after a locale switch
Status: claimed by opencode-fixer at 2026-10-12T07:27:09Z

**Severity:** minor
**Affected area:** Settings — `lib/features/settings/presentation/profile_screen.dart`
**Reported by:** codebase audit

## Description

AGENTS.md documents the "i18n Locale Switching Gotcha": text resolved once and cached outside `build` goes stale when the user changes the app language in the Profile screen.

`ProfileScreen` (a `StatefulWidget`) caches the localized error message in the `_error` field:

- `lib/features/settings/presentation/profile_screen.dart:89` — `_error = AppLocalizations.of(context)!.somethingWentWrong;` inside the catch of `_loadUserData()` (invoked from `initState`, line 46-48).

`_error` is rendered at `profile_screen.dart:309` (`_error!`). Because the `State` object survives the locale change (the widget is not re-created when `localeProvider` changes), a failure message that was localized as Spanish stays in Spanish after switching to English (and vice-versa) until the profile data is reloaded or the screen is re-entered.

Note `_error = profileResult.error;` (line 59) stores the repository's raw error string, which is never localized at all — same staleness class, plus a missing-localization aspect.

## Steps to reproduce

1. Make profile loading fail (e.g. corrupt the profile box / force the repository to return a failure).
2. Observe the error text in the current language.
3. Switch the app language (Profile → language).
4. Return to the Profile screen without triggering a reload.

**Expected vs Actual**

- **Expected:** the error text re-resolves against the new locale (e.g. resolve `_error` inside `build`, or store an error *key* and localize at render time).
- **Actual:** the previously localized string is displayed in the old language.

## Code analysis

- `lib/features/settings/presentation/profile_screen.dart:33` — `String? _error;` field.
- `lib/features/settings/presentation/profile_screen.dart:46-48` — `initState` calls `_loadUserData()`.
- `lib/features/settings/presentation/profile_screen.dart:85-90` — catch sets `_error` from `AppLocalizations.of(context)!.somethingWentWrong` at capture time.
- `lib/features/settings/presentation/profile_screen.dart:292-309` — `_error!` rendered in `build`.

## Suggested approach

Store a sentinel (e.g. an error enum or `null` + a `hasLocalizedError` flag) and resolve the string inside `build` via `AppLocalizations.of(context)!.somethingWentWrong`, so it follows the current locale. For the repository error string (line 59), map it to an l10n key at render time instead of displaying the raw string.
