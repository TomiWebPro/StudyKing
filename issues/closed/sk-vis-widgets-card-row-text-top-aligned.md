# Row-based cards top-pin their text block while leading/trailing affordances center

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone, 120 logical px card)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375x1.0_light.png (375px phone, 160 logical px card)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375x2.0_light.png (375px phone, 2.0x text scale)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard `Row` > `Expanded` > `Column`, ~lines 31-44)

## Current
The title/subtitle block hugs the top of the card while the leading icon and the trailing chevron are vertically centered, so the card reads top-heavy and the gap grows as the card gets taller.

Measured from the PNGs (2x DPR, logical px after /2):
- `dashboard_nav_card_en_375_light.png` (120 px card): text ink y=25.5-62 (block center 43.75), icon y=48.5-71 (center 59.75), chevron y=54.5-65 (center 59.75) → text block is **16 px above** the icon/chevron center.
- `dashboard_nav_card_en_375x1.0_light.png` (160 px card): the text ink is at the **same** y=25.5-62 (center 43.75) while the icon moved to y=68.5-91 (center 79.75) → **36 px above**. The text does not move when the card grows, proving it is pinned to the top padding (12 px) rather than centered.
- At 2.0x text scale the text block is y=31-100.5 (center 65.75) vs icon center 79.75 → still 14 px above, and the fixed-height card leaves the bottom half empty.

Cause: `Expanded(child: Column(...))` has the default `mainAxisSize: MainAxisSize.max`, so the Column fills the Row's full cross-axis height and lays its children out from the top (`mainAxisAlignment.start`). The Row centers the Column box, not its contents. `ListTile`-based rows (e.g. `LessonListItem`) center the whole text block, so the same row role behaves differently between widgets.

## Proposed
Widget-level, one-line fix in `DashboardNavCard`: add `mainAxisSize: MainAxisSize.min` to the text `Column` (keep `crossAxisAlignment: CrossAxisAlignment.start`), or wrap it in `Center`. The title/subtitle block then centers against the icon and chevron at every card height and text scale. Apply the same rule to the other `Row > Expanded > Column` sites that are height-constrained (the pattern occurs in ~19 widgets across dashboard/planner/practice/settings); a small shared `RowTextBlock` helper would keep it consistent.

## Acceptance
- [ ] Phone 375px: title/subtitle block center is within ±1 logical px of the leading icon and chevron centers in the nav card at 1.0x and 2.0x text scale, with no clipping
- [ ] Desktop 1200px+: same vertical centering in the 160 px tall card, en and es
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
