# Dark theme collapses Card, sheet and input surfaces into one tone

Status: claimed by codex at 2026-12-12T19:12:03Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-165924-0b1dc309/tutor_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-165924-0b1dc309/tutor_screen_en_375_light.png (375px phone, light)
- build/screenshots/20261212-165924-0b1dc309/practice_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-165924-0b1dc309/overlay_confirmation_en_375_dark.png (375px phone, dark dialog)
Source:
- lib/core/theme/app_theme.dart (CardThemeData, ~lines 228-239; BottomSheetThemeData, ~lines 293-296; InputDecorationTheme fillColor, ~line 389; dark ColorScheme, ~lines 455-465)
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (LessonProgressBar container, ~line 44)

## Current
In dark mode the Card fill, the bottom-sheet fill and the filled input fill all resolve to `surfaceContainerLow` (`#172628`), so a card nested in a sheet, a text field nested in a card, or the lesson progress band on top of the tutor card has exactly 1.00:1 fill contrast. Measured in `tutor_screen_en_375_dark.png`: the full-width progress band (y≈56-131dp) is `#172628` and the tutor Card (y≈450-775dp) is also `#172628` - the band is only visible thanks to its bottom hairline. In `tutor_screen_en_375_light.png` the same band is `#EEF4F0` on a `#FFFFFF` card (1.12:1), because CardTheme's light branch uses `surfaceContainerLowest` while every other surface uses `surfaceContainerLow`. The hierarchy therefore exists in light and disappears in dark, and the light/dark branches of the same theme file disagree about which role the Card plays.

## Proposed
Make the surface roles brightness-aware in one place (theme-level, affects every screen - no per-screen changes):
- Keep Card = `surfaceContainerLowest` in light; in dark either keep Card on `surfaceContainerLow` and move nested surfaces (bottom sheet, filled input, default chip fill) up to `surfaceContainer`/`surfaceContainerHigh`, or move the Card to a distinct tone. The goal is that each nesting level steps exactly one surface-container tone in both themes.
- Expose the mapping as a semantic getter (e.g. `AppTheme.cardSurface(context)` / `sheetSurface(context)` / `fieldSurface(context)`) so widgets such as `LessonProgressBar` do not read raw `surfaceContainerLow` directly.
- Do not change the existing Card outline (`outlineVariant`) or the dialog role (`surfaceContainerHigh`).

## Acceptance
- [ ] Phone 375px dark: the LessonProgressBar band, the bottom-sheet surface and a filled text field each differ from the Card fill by at least one surface-container step (contrast ≥ 1.1:1); light theme keeps Card `#FFFFFF` vs nested `#EEF4F0`
- [ ] Desktop 1200px+: the same tonal separation is visible in the 1200px dark goldens
- [ ] Text/icon contrast on every affected surface stays ≥ 4.5:1 for body text and ≥ 3:1 for icons in both themes
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
