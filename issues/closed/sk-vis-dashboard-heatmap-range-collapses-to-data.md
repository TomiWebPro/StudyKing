# Heatmap collapses to the data range instead of a trailing year, leaving the card mostly empty

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z (took over from codex-vis-fixes, stale)
Shard: dashboard
Screenshots:
- build/screenshots/20261211-092751-1352f2ef/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-092751-1352f2ef/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261211-092751-1352f2ef/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap.build, `startDate`/`weeksCount` ~lines 58-69, columns ~lines 71-88)

## Current
`startDate` is the Monday of the first activity when `dailyTrend` is not
empty, and only falls back to `today - 52 weeks` when it is empty. The grid
therefore grows with the data instead of showing a fixed trailing year: with
the 7-day golden fixture it renders just 2 week columns. Pixel check on
`daily_activity_heatmap_en_375_light.png` (2x DPR): the grid is exactly two
24px-wide cell columns (x 52-75 and 80-103 device px) inside a ~341 logical px
wide scroll area - roughly 85% of the card is empty. The same widget in
`dashboard_screen` (no trend data) spans 53 weeks. The comment above the
calculation says the grid should "always span at least the trailing year", so
the populated case contradicts the documented design, and the card's density
changes drastically with how much history happens to exist.

## Proposed
Widget-level (daily_activity_heatmap.dart): always anchor the window to the
trailing year. Compute `trailingYearStart` = Monday of the week containing
`today - 364 days`, then use `startDate = firstActivityMonday.isBefore(trailingYearStart) ? firstActivityMonday : trailingYearStart`
(i.e. min of the two) so older data is still included but a recent single day
never shrinks the grid. Keep `weeksCount` derived from `startDate`/`endDate`.
Add a widget test with one activity yesterday asserting >= 53 columns.

## Acceptance
- [ ] Phone 375px: with a single recent activity the grid still spans a full trailing year (>= 53 week columns), not 2; the card is no longer mostly empty
- [ ] Phone 375px: activity older than a year still widens the grid (no data is hidden)
- [ ] Desktop 1200px+: same window logic, grid fits without overflow
- [ ] en and es month labels cover the same window
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
