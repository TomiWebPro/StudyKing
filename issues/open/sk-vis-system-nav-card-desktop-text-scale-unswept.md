# Nav card text-scale sweep stops at phone width - no 1200px 1.5x/2.0x goldens

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_1200_light.png (1200px desktop, 1x only)
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_es_1200_dark.png (1200px desktop, es, dark, 1x only)
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375x2.0_light.png (375px phone, 2.0x - the only width that is swept)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_1200x2.0_light.png (1200px desktop, 2.0x - sibling widget that does sweep both sizes)
Source:
- test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart (`sweep: const [Size(375, 120)]` ~line 49)
- test/helpers/visual_goldens.dart (visualMatrix default `sweep = [phone, desktop]` ~line 51; sweep loop ~lines 102-115)

## Current
The nav card is the only one of the three dashboard widgets in this run whose text-scale sweep is limited to one width. `visualMatrix` defaults to sweeping both 375 and 1200 (`visual_goldens.dart:51`), `daily_activity_heatmap` passes both sizes, and `summary_row` keeps the default - but `dashboard_nav_card` overrides `sweep` with the 375 cell only. The run therefore contains `dashboard_nav_card_en_375x2.0_light.png` but no `dashboard_nav_card_en_1200x2.0_light.png`, and no 1.5x/2.0x 1200 cells in any locale/theme (22 nav-card PNGs vs 32 for each sibling). The card is the only interactive widget of the three and the only one whose 1200px layout is a different arrangement - icon and text on the leading edge, chevron pushed to the far trailing edge across ~1100dp - so the 2.0x desktop cell is the only place where "text grows at the leading edge of a very wide row while the chevron stays pinned" is ever rendered and compared. The 375 sweep is the harsher vertical case, but it does not cover the desktop arrangement.

## Proposed
Test-level change, mirroring the heatmap test (no production change by itself): in `dashboard_nav_card_golden_test.dart`, drop the `sweep:` override (or set it to `const [Size(375, 120), Size(1200, 120)]`) so the existing 1.5x/2.0x scales also run at desktop width. That adds the 1200 x 1.5/2.0 cells for en/es x light/dark (8 new non-duplicate PNGs; the harness also emits 1.0x duplicates, which are covered by `sk-vis-system-scale-one-goldens-duplicated`). Record the baselines, and if a cell shows the two-line text block overflowing the 120dp card height, fix the card (flex/ellipsize the text column) rather than enlarging the golden size.

## Acceptance
- [ ] Phone 375px: existing 375 cells unchanged (byte-identical)
- [ ] Desktop 1200px+: `dashboard_nav_card_{en,es}_1200x{1.5,2.0}_{light,dark}.png` exist and match, with no overflow stripe in any cell
- [ ] No `flutter analyze` warnings; affected golden tests pass
- [ ] Follows AGENTS.md (golden conventions, hand-written fixtures)
