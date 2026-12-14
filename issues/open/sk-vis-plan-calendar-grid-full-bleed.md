# Calendar tab: grid and month header run edge-to-edge at phone width instead of using the 12px screen gutter

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-031246-2da906a7/planner_populated_calendar_en_375_light.png (375px phone)
- build/screenshots/20261214-031246-2da906a7/planner_populated_calendar_es_375_light.png (375px phone, es)
- build/screenshots/20261214-031246-2da906a7/planner_populated_calendar_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/planner_screen.dart (CalendarViewWidget instantiated directly as TabBarView child, ~line 354)
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (CalendarViewWidget.build: Center > ConstrainedBox > Column, no horizontal padding, ~lines 58-104)
- lib/core/utils/responsive.dart (ResponsiveUtils.screenPadding: 12 at xs, 32 at lg, ~line 97)

## Current
On the Calendar tab at 375 px the calendar is the only surface without the screen gutter: the 7 day columns span the full 375 px viewport (cell width 375/7 = 53.6 px), the first weekday header and day number start at x≈0, the Sunday column touches x=375, and the month chevrons sit on the screen edges. The TabBar directly above starts at x=12, and every other planner surface (cards, subjects, roadmaps) starts at x=12 because they are wrapped in the screen padding. At 1200 px the `Center` + `ConstrainedBox(maxWidth: 840)` keeps the grid on the 840 px column (x=180..1020), so the defect is phone-only - the grid is simply not wrapped in `ResponsiveUtils.screenPadding` like its siblings.

## Proposed
Widget-level change in `calendar_view_widget.dart`: wrap the `Column` inside the existing `ConstrainedBox` with `Padding(padding: ResponsiveUtils.screenPadding(context), child: ...)`. The `Center` + `ConstrainedBox(formMaxWidth)` already handles desktop centering, so applying only the screen padding keeps 1200 px unchanged while pulling the phone grid in to the 12 px gutter. Day cells become (375 − 24)/7 = 50.1 px wide at 375; the `mainAxisExtent` math (`bounds.maxWidth / 7`, `minimum = scale(32) + 16`) still works against the padded width, and the today ring stays centered in its cell automatically.

## Acceptance
- [ ] Phone 375px: month header, weekday headers and all 7 day columns respect the 12px gutter; day columns measure 50.1px (not 53.6px); today marker stays centered in its cell and no day number is clipped
- [ ] Desktop 1200px+: unchanged (840px column at x=180..1020, 120px cells)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
