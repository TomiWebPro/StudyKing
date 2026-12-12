# Practice mode card titles/subtitles fall below 4.5:1 contrast in light theme

Status: claimed by codex-study at 2026-12-12T10:38:16Z
Shard: flows
Screenshots:
- build/screenshots/20261212-060336-954c8f30/practice_modes_en_375_light.png (375px phone)
- build/screenshots/20261212-060336-954c8f30/practice_modes_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/widgets/practice_mode_card.dart (PracticeModeCard, ~lines 44-83)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (PracticeModeGrid, ~lines 113-195; accent colors passed in)
- lib/core/theme/app_theme.dart (lightTheme, ~lines 301-314; seed color)

## Current
In light theme every enabled mode card paints its title (`AppWeight.title` = w600) and subtitle (`bodySmall`) in the card's accent color (`primary`/`secondary`/`tertiary`/`error`) on top of a 10%-alpha tint of that same accent over `surfaceContainerHighest`. Measured WCAG ratios with the exact theme (`ColorScheme.fromSeed(0xFF673AB7, light)`) and the same alpha blend the widget performs: primary **4.39:1**, secondary **4.40:1**, tertiary **4.40:1**, error **4.26:1** - all below the 4.5:1 AA threshold for normal-size text (the title is 14px w600, not WCAG "large text"). Dark theme measures 5.7-5.8:1 and is fine. The colors are locale-independent, so `es` has the same ratios; the defect is visible on both phone and desktop since only the column count changes.

## Proposed
Widget-level fix in `PracticeModeCard`: keep the accent for the icon tile and the optional badge, but paint the title with `colorScheme.onSurface` and the subtitle with `colorScheme.onSurfaceVariant` (both pass AA on the tinted surface), or use the matching `on*Container` role for each accent while keeping the 10% tint. Keep the disabled state (`onSurfaceVariant` on `surfaceContainerHighest`) visually distinct from the enabled one. No screen-level changes.

## Acceptance
- [ ] Phone 375px: title and subtitle of every enabled mode card measure >= 4.5:1 against the rendered card background in light theme (all four accents, en and es); `es` labels do not clip after the change
- [ ] Desktop 1200px+: same ratios with the 5-column grid; the due-count badge stays legible (`onError` on `error`)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (`practice_mode_card_test.dart`, `practice_mode_grid_test.dart`, `practice_screen_golden_test.dart`)
- [ ] Follows AGENTS.md (hand-written fakes, Riverpod overrides where needed, i18n rules)
