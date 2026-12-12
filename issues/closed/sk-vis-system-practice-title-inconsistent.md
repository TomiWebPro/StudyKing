# Practice destination is named three different ways

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (PracticeScreen, AppBar title, ~line 1036)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (PracticeModeGrid, section header, ~line 88)
- lib/main.dart (NavigationBar destination label, ~line 374)

## Current
The same destination carries three different names in one view: the app bar
reads "Practice Mode" (singular, `l10n.practiceMode`), the section directly
below it reads "Practice Modes" (plural, `l10n.practiceModes`), and the bottom
navigation destination is "Practice" (`l10n.practice`). In `es` this becomes
"Modo de Práctica" / "Modos de Práctica" / "Práctica". The screen title
contradicts itself one line apart, and neither app-bar string matches the
navigation label the user tapped to get here.

## Proposed
Navigation-level naming cleanup (screen-level scope, no layout change):
- AppBar title → `l10n.practice` ("Practice" / "Práctica"), matching the
  bottom-navigation destination.
- Keep `l10n.practiceModes` ("Practice Modes" / "Modos de Práctica") for the
  grid section header, which correctly describes the collection of modes.
Alternatively keep a singular app-bar title and rename the section, but one
singular/plural pair must go. Do not introduce a new ARB key if an existing
one fits; regenerate localizations after the change.

## Acceptance
- [ ] Phone 375px: app-bar title and bottom-nav destination read the same
      word in `en` and `es`; the grid header stays plural.
- [ ] Desktop 1200px+: same strings as phone (no width-dependent naming).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
      (regenerate practice goldens after the string change).
- [ ] Follows AGENTS.md (i18n rules, no hardcoded strings).
