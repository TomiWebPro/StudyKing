# Quick Guide caches welcome message and suggested prompts → stale after locale switch
Status: claimed by opencode-agent at 2026-10-12T06:05:05Z

## Severity
Minor — Quick Guide content stays in the old language after changing the app language

## Affected area
`lib/features/quickguide/presentation/quick_guide_screen.dart` (`_QuickGuideScreenState.didChangeDependencies`)

## Description
The Quick Guide screen resolves its core localized content once into `State` fields under an isEmpty guard:

```dart
@override
void didChangeDependencies() {
  super.didChangeDependencies();
  if (_messages.isEmpty) {
    final l10n = AppLocalizations.of(context)!;
    _messages = [ ... content: l10n.quickGuideWelcomeMessage ... ];
    _suggestedPrompts = [l10n.suggestedPromptExplain, l10n.suggestedPromptQuiz, l10n.suggestedPromptMath];
  }
}
```

`_messages` is rendered by `MessageListWidget(messages: _messages)` (`:348`) and `_suggestedPrompts` by `SuggestedPromptsWidget(prompts: _suggestedPrompts)` (`:357`) — the primary content of the screen. The app uses per-tab `Navigator`s (`lib/main.dart:642-675`) and Quick Guide is pushed as a route (`AppRoutes.quickGuide` → `const QuickGuideScreen()`, `lib/core/routes/app_router.dart:38, 158-159`), so its `State` survives tab switches. When the user changes the language in Profile (on another tab), `MaterialApp` rebuilds with the new locale and `didChangeDependencies` re-fires on the still-mounted screen — but the `if (_messages.isEmpty)` guard skips re-resolution, so the welcome message and the three suggested prompts keep displaying in the old language.

This is the same defect class as the open issue `cached-localized-strings-stale-after-locale-switch.md`, but that issue's 12-site table does not include `quick_guide_screen.dart`, and the mechanism here differs slightly (one-time `didChangeDependencies` initialization guarded by `isEmpty`, rather than assignment in an async callback).

## Steps to reproduce
1. On any locale, open the Quick Guide (Dashboard header → Quick Guide, or Settings → Quick Guide) so the route is pushed onto its tab's navigator.
2. Switch to the Settings tab → Profile → change the language (e.g. English → Español).
3. Switch back to the tab holding the Quick Guide.

**Expected vs Actual**

- **Expected:** the welcome message and suggested prompts re-resolve against the new locale (per AGENTS.md's "i18n Locale Switching Gotcha": read `l10n` inside `build`).
- **Actual:** the welcome message and all three suggested prompts remain in the previous language until the screen is re-entered (popped and pushed again).

## Code analysis
- `lib/features/quickguide/presentation/quick_guide_screen.dart:62-83` — `didChangeDependencies` caches `l10n.quickGuideWelcomeMessage` (`:73`) and `_suggestedPrompts` (`:77-81`) under `if (_messages.isEmpty)` (`:65`).
- `lib/features/quickguide/presentation/quick_guide_screen.dart:348, 357` — `_messages` / `_suggestedPrompts` rendered from the cached fields.
- `lib/features/quickguide/presentation/quick_guide_screen.dart:56-57` — the `State` fields (`_messages`, `_suggestedPrompts`) that outlive the locale change.
- `lib/main.dart:642-675` — per-tab `Navigator`s keep pushed routes (and their `State`) alive across tab switches and locale changes.
- `lib/core/routes/app_router.dart:38, 158-159` — Quick Guide is a pushed route (`/quick-guide`), not a rebuilt tab root.
- AGENTS.md "i18n Locale Switching Gotcha": never cache `l10n`-resolved strings in `State`; resolve inside `build`.

## Suggested approach
Don't store localized text in `State`. Options: (a) resolve `AppLocalizations.of(context)!.quickGuideWelcomeMessage` / `suggestedPrompt*` inside `build` when `_messages.isEmpty` (build always sees the current locale); (b) keep raw content in the fields and localize at render time; or (c) drop the `isEmpty` guard and re-initialize when `AppLocalizations.of(context)!.localeName` changes (compare against a cached `_localeName` field). Option (a) is simplest and matches the AGENTS.md guidance.
