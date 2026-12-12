# Checklist rows stretch to 1120dp on desktop, stranding the chevron ~800dp from the label

Status: claimed by codex-study at 2026-12-12T10:39:34Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-104231-c844b673/dashboard_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-104231-c844b673/dashboard_screen_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-104231-c844b673/dashboard_screen_en_375_light.png (375px phone, for the tight reference)
Source:
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (item Row: Expanded text column ~lines 220-314, trailing `Icon(Icons.chevron_right)` ~lines 315-321)
- lib/features/dashboard/presentation/dashboard_screen.dart (EmptyDashboardChecklist usage ~lines 200-202)
- lib/core/utils/responsive.dart (ResponsiveUtils.dashboardMaxWidth = 1120, ~line 40)

## Current
At 1200px the checklist card is 1120dp wide, so each Getting Started row is ~1080dp wide: the 48dp icon and title/subtitle column hug the left edge (the title "Add Subject" ends before x≈220dp) while the `chevron_right` affordance is pinned to the far right at x≈1140dp, leaving roughly 800-900dp of empty row between the text and its chevron. The same row on the 375px phone golden is tight and reads correctly, so this is purely the wide-layout behaviour: the chevron stops reading as the affordance of the row it belongs to. In `es` the text measure is slightly wider but the gap is the same. `ResponsiveUtils.dashboardMaxWidth` is intentionally 1120 for the dashboard column, so the row needs to adapt inside it rather than the column shrinking.

## Proposed
Widget-level change in `empty_dashboard_checklist.dart`: at `ResponsiveUtils.breakpointOf(context).isLg` (≥1200dp) lay the four items out as a 2×2 grid (each item ~530dp, using `ResponsiveUtils.cardRows(items, columns: 2, gap: ...)` or a Wrap of equal-width boxes), keeping the per-item border highlight, Next Step badge, hint row and chevron inside each half-width item. Below `lg` keep the current single column unchanged. Cheapest fallback if a grid is out of scope: cap each row's inner content (icon + text + chevron) at ~640dp, start-aligned, so the chevron stays within ~200dp of the text. Regenerate the affected `dashboard_screen_*` goldens.

## Acceptance
- [ ] Phone 375px: unchanged single-column checklist; en/es rows keep their current wrapping and chevron placement
- [ ] Desktop 1200px+: each checklist item is at most ~560dp wide (2×2 grid) or the row content is capped at ~640dp, so the chevron sits within ~200dp of the text block instead of at the card edge; en/es light/dark goldens updated
- [ ] Text scale 2.0 at 1200px: no horizontal overflow and no clipped title/subtitle in either layout
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
