# 10% semantic tints lose their hue on dark surfaces

Status: claimed by codex at 2026-12-12T19:12:05Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-165924-0b1dc309/practice_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-165924-0b1dc309/practice_screen_en_375_light.png (375px phone, light)
Source:
- lib/features/practice/presentation/widgets/practice_mode_card.dart (PracticeModeCard tint, ~lines 48-53)
- lib/core/widgets/row_leading.dart (RowLeading.tile, ~lines 23-35)
- lib/core/theme/app_theme.dart (dark ColorScheme, ~lines 455-465)

## Current
Semantic tints are painted as `color.withValues(alpha: 0.1)` directly over the current surface. On light surfaces this reads clearly (`PracticeModeCard` tints measured `#F3ECEA` warm for tertiary and `#E6F0EF` mint for primary in `practice_screen_en_375_light.png`), but the same 10% over the dark card fill `#172628` produces `#2E3433` and `#213938` in `practice_screen_en_375_dark.png` - near-neutral greys where the hue difference between modes is barely perceptible and the icon carries all of the mode identity. The identical pattern is used by the shared `RowLeading.tile` (icon container on every list row and mode card), lesson badges, subject and session rows, so the flatness is app-wide rather than one card's choice.

## Proposed
Add one shared helper (e.g. `AppTheme.tintedSurface(BuildContext context, Color color)`) that blends with a brightness-aware alpha - roughly 0.10 in light and 0.20-0.24 in dark - or mixes toward `surfaceContainerHighest` in dark instead of the card fill. Use it in `PracticeModeCard` and `RowLeading.tile` (widget-level scope, then the remaining hand-rolled `alpha: 0.1` sites can migrate incrementally). Keep the icon at full color and do not change text colors.

## Acceptance
- [ ] Phone 375px dark: every tinted mode-card/icon-tile surface differs perceptibly from the untinted Card fill (ΔE00 ≥ 3) and adjacent modes remain distinguishable from each other; light-theme values are unchanged
- [ ] Desktop 1200px+: the same tint values render on the 1200px dark goldens
- [ ] Icon and label contrast on tinted surfaces stays ≥ 4.5:1 in both themes
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
