# Planner day cards and calendar ignore the injected clock, so "Today/Missed/Catch up" states flip with the machine date

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200x2.0_light.png (1200px desktop, text scale 2.0)

Source:
- lib/features/planner/presentation/widgets/daily_plan_card.dart (DailyPlanCard, ~24-34, 88-94, 164)
- lib/features/planner/presentation/widgets/daily_plans_section.dart (DailyPlansSection, ~27)
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (CalendarViewWidget, ~38, 138, 178)
- lib/features/planner/providers/planner_providers.dart (clockProvider, ~39)
- test/features/planner/presentation/planner_screen_golden_test.dart (_FixedClock override, ~32, 97)

## Current
The planner goldens inject a fixed clock (2026-01-15) specifically so renders are deterministic, but the widgets that paint the day schedule bypass it: `DailyPlanCard._isPast`/`_isToday`, `DailyPlansSection`'s missed-day count and `CalendarViewWidget` all call `DateTime.now()` directly. As a result the Today/Missed badge, the past-day opacity, the "Catch up" action and the calendar's past-day styling in the PNGs are computed from the wall clock of the machine that ran the export, not from the fixture clock, so the same PNG content changes from one day to the next and the goldens cannot be reproduced. `CalendarViewWidget` is especially inconsistent: it already accepts an injectable `asOf` (~16) but only uses it for the body (~138) while `_currentMonth` (~38) and `isPast` (~178) still read `DateTime.now()`.

## Proposed
Widget-level fix in the planner presentation layer:
- Make `DailyPlanCard` and `DailyPlansSection` read `ref.watch(clockProvider).now()` (or accept a `now` parameter passed down from `StudyPlanTab`), and derive `isPast`/`isToday`/missed-day counts from it.
- In `CalendarViewWidget`, use `widget.asOf ?? DateTime.now()` consistently for `_currentMonth`, the day grid and `isPast`, so a pinned date fully pins the render.
- Keep the existing `clockProvider` override in the golden test; it should now actually control these widgets.

## Acceptance
- [ ] Phone 375px: with clockProvider pinned to 2026-01-15, the first plan day renders as "Today" (no red "Missed" badge, no "Catch up" button) instead of a past day
- [ ] Desktop 1200px+: the same PNG renders identically when the export is re-run on a different system date (verified by overriding clockProvider, not by changing the machine date)
- [ ] `CalendarViewWidget(asOf: ...)` renders the pinned month and past-day styling, with no direct `DateTime.now()` left in `daily_plan_card.dart` / `daily_plans_section.dart` / `calendar_view_widget.dart`
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
