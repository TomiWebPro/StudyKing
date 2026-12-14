# Day numbers jump up in calendar cells that have a session label

Status: claimed by sk-fixer-5h at 2026-12-13T21:53:09Z
Shard: plan
Screenshots:
- build/screenshots/20261213-035135-f4211e14/planner_populated_calendar_en_375_light.png (375px phone)
- build/screenshots/20261213-035135-f4211e14/planner_populated_calendar_es_375_light.png (375px phone, es)
- build/screenshots/20261213-035135-f4211e14/planner_populated_calendar_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-035135-f4211e14/planner_populated_calendar_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (_buildDayCell, Center + Column, ~lines 271-308)

## Current

Every day cell is `Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text('$day'), if (dailyPlan != null && !dailyPlan.isRestDay) FittedBox(Text(minutesCountMetric)), if (hasMilestone) dot]))`. Because the column is centred, a cell that carries a minutes label (or a milestone dot) is taller and its day number is pushed upward, while plain cells keep their number in the middle. In the same week row of the January 2026 grid, days 14 and 16 (which show `60 min`) have their numbers at y≈323dp while 12, 13, 17 and 18 sit at y≈334dp on 375px - an 11dp step; the same 11dp offset is measured at 1200px (14/16 at y≈465.5dp vs the rest at y≈476.5dp). The row therefore has a ragged number baseline, and the size of the step grows with text scale (the minutes line and dot scale too). It is a layout-level defect, identical in `en` and `es`, light and dark.

## Proposed

Widget-level fix in `CalendarViewWidget._buildDayCell`, keeping all colours/semantics:

- Stop centring the whole stack. Give the day number a fixed slot at the top of the cell (e.g. `Column(crossAxisAlignment: CrossAxisAlignment.center, children: [SizedBox(height: <line height>, child: Center(Text('$day'))), if (...) FittedBox(Text(minutes)), if (...) dot])`), or use a `Stack` with the number `Positioned(top: ...)` and the minutes/milestone anchored at the bottom.
- The number slot must be identical for cells with 0, 1 or 2 extra lines, so one-line and two-line cells share a baseline within the same week row.
- The `isToday` treatment (background + border) and the tappable/semantics wrapper stay unchanged.

## Acceptance

- [ ] Phone 375px: in any week row, day numbers with and without a `60 min` label share one baseline (measured top-edge delta ≤1dp), en and es
- [ ] Desktop 1200px+: same single baseline per row; cells with the milestone dot also keep the number aligned
- [ ] At 2.0x text scale the minutes label still fits the cell (no overflow) and the number does not move between rows
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
