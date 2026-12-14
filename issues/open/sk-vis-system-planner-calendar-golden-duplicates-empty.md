# planner_calendar empty-state goldens are byte-exact clones of planner_empty - the calendar is never rendered

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-225656-6d78b124/planner_calendar_en_375_light.png (375px phone, identical md5 to planner_empty_en_375_light.png)
- build/screenshots/20261213-225656-6d78b124/planner_calendar_en_1200_dark.png (1200px desktop dark, identical md5 to planner_empty_en_1200_dark.png)
- build/screenshots/20261213-225656-6d78b124/planner_calendar_es_375_dark.png (375px phone, es, dark - identical md5 to planner_empty_es_375_dark.png)
- build/screenshots/20261213-225656-6d78b124/planner_empty_en_375_light.png (the empty state it duplicates)
Source:
- test/features/planner/presentation/planner_screen_golden_test.dart (planner_calendar matrix `buildPlannerGolden(..., tab: 1)` without `populated: true`, ~lines 330-338)
- test/features/planner/presentation/planner_screen_golden_test.dart (planner_populated_calendar interactive golden, ~lines 276-324)
- lib/features/planner/presentation/planner_screen.dart (no-plan branch renders `EmptyStateWidget(title: l10n.noStudyPlanYet)` before any tab content, ~line 376)

## Current
The `planner_calendar` visual matrix is generated with `tab: 1` but without a populated plan, so the planner short-circuits to its no-plan empty state and the Calendar tab never renders. Measured across the whole run: all 8 `planner_calendar` PNGs (en/es × 375/1200 × light/dark) are byte-identical (same md5) to the matching `planner_empty` PNGs - e.g. `planner_calendar_en_375_light.png == planner_empty_en_375_light.png`. The family therefore adds zero coverage while its name suggests the calendar is swept across 8 cells. The only real calendar coverage is `planner_populated_calendar_*`, which is an interactive golden and therefore light-theme only, with no text-scale sweep - so CalendarViewWidget has no dark-theme, no 1.5x/2.0x and no wide-desktop golden at all.

## Proposed
Test-level change in `planner_screen_golden_test.dart` (system-level scope: empty-state / calendar coverage, no production UI change required):
- Render the `planner_calendar` matrix with `populated: true` (reuse the fixture the interactive golden already uses) so tab 1 actually shows `CalendarViewWidget` in en/es × phone/desktop × light/dark.
- Add an explicit guard so the family cannot silently regress to the empty state again, e.g. in the matrix builder `expect(find.byType(CalendarViewWidget), findsOneWidget)` and a pixel assertion that the calendar PNG differs from the matching `planner_empty` PNG (the same "assert the variant actually changes pixels" pattern the app_shell a11y variants should adopt).
- If a populated calendar sweep is deemed too costly, delete the `planner_calendar` family entirely rather than keeping an empty-state clone under a calendar name - and note the remaining gap in the interactive golden.

## Acceptance
- [ ] Phone 375px: `planner_calendar` renders `CalendarViewWidget` and its PNG differs from `planner_empty` for en and es, light and dark
- [ ] Desktop 1200px+: same, and the calendar grid is readable without clipping at 2.0x text scale
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
