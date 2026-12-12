# Daily activity heatmap opens scrolled to the oldest week, hiding recent activity

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z (took over from codex-vis-fixes, stale)
Shard: dashboard
Screenshots:
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_es_375_light.png (375px phone, es)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap, columns Row inside SingleChildScrollView, ~line 131)

## Current
The trailing-year grid is ~53 weeks x 14px = ~742 logical px wide, but a 375px phone viewport shows only ~330px of it. The columns are built oldest-to-newest and the horizontal `SingleChildScrollView` starts at offset 0, so the first thing the user sees is activity from roughly a year ago while the most recent weeks (including today) are off-screen to the right. There is no scrollbar or edge hint showing that more content exists.

## Proposed
Start at the most recent week: either reverse the column order and set `reverse: true` on the scroll view (keeping month-label offsets in sync), or attach a `ScrollController` and jump to `maxScrollExtent` after the first layout. Keep the weekday column fixed on the left. A subtle right-edge fade would make the scrollability discoverable at near-zero cost.

## Acceptance
- [ ] Phone 375px: on first paint the rightmost visible column is the current week, so today's cell is visible without scrolling.
- [ ] Desktop 1200px+: the grid fits without scrolling and behavior is unchanged.
- [ ] Month labels stay aligned with their columns in both `en` and `es`.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
