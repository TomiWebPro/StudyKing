# Practice mode grid leaves a lone card in the final row

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (GridView.count, ~lines 94-100)
- lib/core/utils/responsive.dart (ResponsiveUtils.gridCrossAxisCount, ~lines 95-107)

## Current
There are 5 `PracticeModeCard`s in a fixed `GridView.count` that uses 2 columns below 840px and 4 columns above it, so the fifth card ("Manual") always starts a new row alone: at 375/768 it is a half-width tile with an empty half-cell beside it, and at 1200/1920 it is a quarter-width tile with three empty cells beside it (`practice_screen_en_375_light.png`, `practice_screen_en_1200_light.png`). The grid still reserves the full row height for that single card, so the section ends with a large empty band and a visibly left-heavy, unfinished-looking row at every breakpoint.

This is separate from `sk-vis-flows-practice-mode-grid-breakpoint-sizing` (which covers tile width not being monotonic across breakpoints) and from `sk-vis-flows-practice-mode-grid-text-scale` (which covers aspect ratio at large text): here the tile sizes are fine; the problem is the trailing orphan cell, which no breakpoint can avoid because 5 is odd and not a multiple of 4.

## Proposed
Keep the same cards and spacing, but make the final row deliberate. Widget-level change in `practice_mode_grid.dart`:

- Replace `GridView.count` with a `Wrap(spacing: 12, runSpacing: 12)` (or a `GridView` with a custom layout) where each card is wrapped in a `SizedBox` of `tileWidth = (contentWidth - 12 * (columns - 1)) / columns`.
- When `cards.length % columns != 0`, give the last card the remaining width of its row: `tileWidth * remaining + 12 * (remaining - 1)`, so the row is always full.
- Keep `columns` from `ResponsiveUtils.gridCrossAxisCount` and the text-scale-aware tile height from the existing aspect-ratio logic so the other open issues stay addressed.

## Acceptance
- [ ] Phone 375px: the fifth card spans both columns (no empty half-cell); the first four cards keep their current 2-column size and 12px gutters
- [ ] Desktop 1200px+: no row contains a single quarter-width card with three empty cells; all five cards remain visible without extra scrolling
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
