# Dashboard loading collapses a dozen cards into four generic skeleton bars

Status: claimed by sk-fixer-5h at 2026-12-13T22:01:32Z
Shard: dashboard
Screenshots:
- build/screenshots/20261213-012031-a788ee5b/dashboard_loading_en_375_light.png (375px phone)
- build/screenshots/20261213-012031-a788ee5b/dashboard_loading_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/dashboard_screen.dart (DashboardScreen.loadingSkeleton, ~line 48; `showSkeleton` usage, ~line 237)
- lib/core/widgets/loading_indicator.dart (CardListSkeleton, ~line 55)

## Current

While the dashboard data is loading, every async card below the fixed nav cards is replaced by `DashboardScreen.loadingSkeleton` = `CardListSkeleton(heights: [150, 260, 88, 88])` (4 shimmer bars). The loaded page has 14+ cards in that slot (summary, export, focus, heatmap, adherence, mastery, remaining lessons, syllabus, workload, due reviews, weak areas, topic breakdown, badges, insights), so the page is several screen-heights shorter while loading and then jumps when the data arrives. The bars also do not match what they stand in for: the first real card is the summary row (a tall multi-row KPI grid, especially at 375 where it is 3 rows), not a 150dp block, and the 88dp pair suggests two nav cards although nav cards render above the skeleton. The export card, which needs no async data, is also hidden during loading because it sits in the non-skeleton branch.

## Proposed

Widget-level change in `dashboard_screen.dart`: make the loading branch mirror the loaded card sequence instead of a fixed 4-bar list, e.g. pass per-card heights (`DashboardCard` already accepts a `loadingSkeleton`): summary (~150 phone / ~120 desktop), heatmap (~260), adherence (~140), mastery (~140), remaining lessons (~110), workload (~120), due reviews (~110), weak areas (~130), topic breakdown (~130), badges (~120). Keep static cards (export, nav cards) rendered during loading. If a full mirror is too brittle, at minimum keep the block count and height order equal to the first four real cards so the top of the page does not reflow.

## Acceptance
- [ ] Phone 375px: the loading dashboard's vertical extent is within one card height of the loaded dashboard at the same data state; the first skeleton matches the summary card's phone height (3 KPI rows)
- [ ] Desktop 1200px+: skeleton count and order match the loaded card sequence; export card stays visible during loading
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)


## Gate verdict

**BLOCKED.** The desktop acceptance requires loading to preserve the card count and order and keep Export visible. The same branch also affects the phone acceptance.

- `dashboard_screen.dart:135–138` defaults a pending checklist to `const ChecklistProgress()`. With the dashboard data still pending, `hasAnyData` is false and this makes `isFirstRun` true. The first-run branch at line 200 omits both the KPI skeleton and `ExportSection` at line 234. The new loading widget test supplies a completed checklist at `dashboard_screen_test.dart:364`, which bypasses this case.
- `dashboard_screen.dart:355,367,518` omits syllabus progress, syllabus breakdown, and learning insights while their values are pending because the conditions require resolved data. If those providers return data, three cards are inserted after loading and the desktop card sequence changes. The test covers 11 cards and compares only the first six body types at `dashboard_screen_test.dart:578–584`.

Keep the loading cards and Export visible while the checklist is pending, and enter the first-run view once the checklist resolves incomplete and there is no dashboard data. Reserve the optional cards' positions while their providers are pending when those cards may appear, then remove a slot if its provider resolves empty. Add a delayed checklist and populated optional providers to the desktop test, and compare the full ordered card sequence.

Scoped `flutter analyze` reported `No issues found!`. Dashboard and visual-state widget and golden tests passed (206 tests), and SummaryRow widget and golden tests passed (16 tests).
