# No RTL goldens for the direction-dependent heatmap and summary row (nav card is the only RTL widget)

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/dashboard_nav_card_en_375_light_rtl.png (375px phone, only RTL golden in the run)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_light.png (375px phone, LTR only)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_1200_light.png (1200px desktop, LTR only)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_es_375_light.png (375px phone, es, LTR only)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (rtl flag ~line 318; page directions ~lines 341-342; PositionedDirectional month band ~lines 236-274; reversed scroll view ~line 386; end-aligned legend ~line 456)
- lib/features/dashboard/presentation/widgets/summary_row.dart (LayoutBuilder + ResponsiveUtils.cardRows ~lines 32-129)
- lib/core/utils/responsive.dart (cardRows Row ~lines 71-92)
- test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart (RTL cells ~lines 51-71)

## Current
This run has 86 PNGs for `dashboard_nav_card`, `summary_row` and `daily_activity_heatmap`, but only the nav card has RTL cells (2 files, en 375/1200, light, 1x). The heatmap contains explicit RTL branches whose interaction with scrolling is exactly what a golden would catch: the month band uses `PositionedDirectional(start: x)` with `x` computed from `gridWidth - stripWidth - offset` (a right-edge origin in RTL) while the scroll view is `reverse: true`, and the weekday column/legend flip sides. The summary row's tile order and last-row spanning rely on direction-aware `Row`s. A mirrored-layout regression (month labels pinned to the wrong edge, scroll starting at the oldest week, legend on the wrong side, reversed metric order) would not appear in any PNG, and the nav card RTL cells are also light-1x only.

## Proposed
Test-level change, mirroring the nav card's RTL block (no production change by itself):
- Wrap the heatmap and summary row golden builders in `Directionality(textDirection: TextDirection.rtl, child: ...)` and emit 375 and 1200 cells for en and es in light, plus 375 dark and 375x2.0.
- Add dark and 2.0x RTL cells for the nav card.
- Assert each RTL PNG differs from its LTR counterpart, so a fixture that fails to flip fails the test.
- Fix whatever the new cells reveal in `daily_activity_heatmap.dart` / `summary_row.dart`.

## Acceptance
- [ ] Phone 375px: heatmap and summary row have RTL goldens in en and es, light and dark, at 1x and 2.0x, each asserted different from its LTR counterpart
- [ ] Desktop 1200px+: RTL cells exist at 1x light; the heatmap mirrors the LTR grid (weekday column on the right, legend at the inline end) and the month band matches the visible weeks when scrolled to both ends
- [ ] Any mirrored-layout defect found is fixed in production code
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
