# Practice mode grid cards get bigger on tablet than on desktop

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1920_light.png (1920px desktop)
Source:
- lib/core/utils/responsive.dart (ResponsiveUtils.gridCrossAxisCount, ~lines 95–107)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (GridView.count, ~lines 94–100)

## Current
`PracticeModeGrid` uses a fixed column count (2 at phone/tablet, 4 from 840px up) with a fixed 1.2 aspect ratio, so the tile size is a pure function of viewport width and is not monotonic:
- 375px phone, 2 columns: card ~161×134 logical px (`practice_screen_en_375_light.png`).
- 768px tablet, still 2 columns: card ~354×294 logical px (`practice_screen_en_768_light.png`) — 2.2× the phone card and bigger than the desktop card.
- 1200px desktop, 4 columns: card ~267×221 (`practice_screen_en_1200_light.png`); with the centered 1024px body from the wide-layout issue it becomes ~223×186, i.e. ~37% narrower than at 768.
- 1920px desktop, 4 columns: card ~447×373 (`practice_screen_en_1920_light.png`).
At the 839→840px boundary the count jumps 2→4: the card goes from ~390px to ~181px wide in one pixel of viewport change. Each card's icon/title/subtitle block is only ~90px tall, so the 768px cards are mostly empty tinted space, and the 5-card grid needs 3 rows (~905px) on tablet versus 2 rows (~455px) on desktop.
This is distinct from `sk-vis-flows-practice-mode-grid-text-scale` (which covers the 1.5x+ aspect-ratio clamp): here the defect appears at 1.0x text scale and is about the column count/width at each breakpoint.

## Proposed
Make tile width bounded instead of column-count driven. In `PracticeModeGrid`, replace `GridView.count(crossAxisCount: …, childAspectRatio: …)` with `GridView` + `SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 240, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: …)` (keeping the text-scale-aware aspect ratio), or at minimum bump `sm` to 3 columns and clamp the tile width. Target: tiles stay ~160–240 logical px wide from 375 through 1920; 5 cards then flow as 2/3/4 columns without the 840px jump. Widget-level change in `practice_mode_grid.dart` (+ optionally `responsive.dart`).

## Acceptance
- [ ] Phone 375px: 2 columns, tile ~160–170px wide (unchanged look)
- [ ] Tablet 768px: tiles ≤ 240px wide (currently ~354px), no oversized empty cards
- [ ] Desktop 1200px and 1920px: tiles ≤ 240px wide and the same column count/size class as tablet (no size inversion)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
