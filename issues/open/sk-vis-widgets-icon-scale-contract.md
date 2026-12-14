# Shared icons scale only where call sites opt in, so 2.0x text renders four icon scales

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375_light.png (375px phone, 1.0x)
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375x1.5_light.png (375px phone, 1.5x)
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375x2.0_light.png (375px phone, 2.0x, StatTile icons)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard.build, leading icon ~lines 45-52, chevron ~lines 65-70)
- lib/core/widgets/row_leading.dart (DirectionalChevron ~lines 41-53; RowLeading.icon ~line 8)
- lib/core/utils/responsive.dart (ResponsiveUtils.iconSize ~lines 67-68)
- lib/core/widgets/stat_tile.dart (StatTile._icon ~lines 70-74)
- lib/core/widgets/section_header.dart (SectionHeader icon ~line 42)

## Current

Icon scaling at large text is applied per call site instead of by the shared
widgets, so the same visual role renders at different sizes on different
screens. Measured on this run's 2x-DPR PNGs: the nav card leading glyph ink
is 57 device px wide at 1.0x and 87 at both 1.5x and 2.0x (the 1.5x clamp),
and the chevron ink is 13 px wide at 1.0x and 20 px at 1.5x/2.0x. But
`DashboardNavCard` is the only one of the 20 `DirectionalChevron` call sites
that passes a scaled size (`responsive.iconSize` at line 66); the other 19
pass nothing (24dp from the IconTheme) or fixed tokens (16dp in
subject_list_screen, 20dp in practice_mode_option, 24dp in
subject_practice_card), and `RowLeading.icon` is fixed at
`AppIconSize.action`. `StatTile` and `SectionHeader` (the summary row PNGs)
were also migrated to `ResponsiveUtils.iconSize`, so at 2.0x the app now shows
four icon scales for one text scale: 36dp (dashboard chevron), 30dp
(summary/section icons), 24dp (list rows, settings, library, lessons,
focus mode) and 16-20dp (dense chevrons). A user moving from the dashboard to
the lessons or settings list at 2.0x sees the icon/text hierarchy change
between screens.

## Proposed

Widget-level change in the shared primitives, not per call site:

- Make `DirectionalChevron` and `RowLeading.icon` scale with text by default
  using the same rule as `StatTile`/`SectionHeader`
  (`MediaQuery.textScalerOf(context).scale(base).clamp(base, base * 1.5)`).
- Keep an explicit fixed `size` (or `scaleWithText: false`) for the dense
  16/20dp chevrons, and document it.
- Remove the per-call-site `ResponsiveUtils.iconSize` from
  `dashboard_nav_card.dart` once the shared widgets own the rule.
- Keep the icons decorative; do not add semantics or change row layout.

## Acceptance

- [ ] Phone 375px at 2.0x: every shared row/chevron icon follows one clamped rule (each role grows by the same factor, max 1.5x); dense variants keep their documented fixed size
- [ ] Desktop 1200px+ at 1.0x: pixel-identical to the current goldens
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
