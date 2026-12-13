# Calendar month grid is clipped and unscrollable at tablet/desktop widths

Status: claimed by codex at 2026-12-12T19:16:24Z
Shard: plan
Screenshots:
- build/screenshots/20261212-135556-15b9e6d2/planner_calendar_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-135556-15b9e6d2/planner_calendar_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-135556-15b9e6d2/planner_calendar_en_375_light.png (375px phone)
Source:
- lib/features/planner/presentation/planner_screen.dart (CalendarViewWidget inserted unconstrained in TabBarView, ~lines 352-369)
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (_CalendarViewWidgetState.build, ~lines 56-96; _buildMonthHeader, ~lines 98-139)

## Current

The day grid is a 7-column `GridView` with `NeverScrollableScrollPhysics` inside an `Expanded`, and `_aspectRatio` returns `1.0` for every breakpoint above xs. Since nothing constrains the calendar's width (unlike the 840dp form column used by the other tabs), each day cell is `screenWidth / 7` tall: 171dp at 1200px, 206dp at 1440px, 274dp at 1920px. A 5-week month therefore needs 857dp at 1200px, but the body under the AppBar + TabBar in the 1200x800 golden is only ~696dp, so the last week (and part of the fourth) is cut off and cannot be reached because scrolling is disabled; at 1920px it is ~1371dp vs ~976dp. The month header is also full-bleed: the chevrons sit at the extreme screen edges while the month label is centered, unlike every other planner surface which is capped at 840dp. Note: this run's `planner_calendar_*` golden renders the no-plan empty state (see the closed `goldens-miss-calendar-roadmaps-tabs`), so the grid itself is not in the capture; the clipping is proven from the source geometry above, and the same golden will show it as soon as a plan is in the fixture.

## Proposed

Widget-level fix in `calendar_view_widget.dart`, optionally plus a constraint in `planner_screen.dart`:
- Wrap the calendar Column in `Center` + `ConstrainedBox(constraints: BoxConstraints(maxWidth: ResponsiveUtils.formMaxWidth))` (or apply `ResponsiveUtils.centeredPadding` like the sibling tabs) so header and grid share the 840dp content column.
- Replace the fixed `_aspectRatio` with a `LayoutBuilder`-derived `childAspectRatio` so `rows * cellHeight <= availableHeight`, and use scrollable physics (or `SingleChildScrollView`) as a fallback instead of `NeverScrollableScrollPhysics`.
- Keep the xs (`0.85`) phone layout unchanged.

## Acceptance

- [ ] Phone 375px: calendar layout unchanged, all days visible
- [ ] Desktop 1200px+: all weeks of a 5- and 6-week month visible without clipping at 1200/1440/1920, or scrollable if they cannot fit
- [ ] Month header chevrons align with the same content gutter as the month label and the rest of the planner
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (no hardcoded widths; reuse `ResponsiveUtils.formMaxWidth`)
