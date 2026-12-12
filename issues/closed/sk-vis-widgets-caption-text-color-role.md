# Caption text is full-strength onSurface in most widgets but muted in a few

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone, widget golden)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone; ListTile subtitle reference)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375px phone; StatTile caption reference)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375_light.png (375px phone; the only AppTheme-rendered widget golden)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard subtitle, ~line 43)
- lib/core/widgets/stat_tile.dart (StatTile label, ~line 37)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget subtitle, ~line 40)
- lib/core/widgets/practice_performance_card.dart (metric caption, ~line 199)
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (ListTile subtitle, ~line 35)
- lib/features/dashboard/presentation/widgets/next_up_card.dart (subtitle, ~line 138)
- lib/features/planner/presentation/widgets/plan_summary_card.dart (bodySmall meta, ~lines 35 and 73)

## Current
The same caption/secondary-text role is rendered in at least two different inks. Measured at 2x DPR on `dashboard_nav_card_en_375_light.png`: the subtitle band (logical y 51-65) is `#1D1B20` = M3 `onSurface`, pixel-identical to the title band above it (y 26-40); the only `onSurfaceVariant` (`#49454F`) ink in the card is the chevron. The dark golden repeats it (`#E6E0E9` subtitle vs `#CAC4D0` chevron), so the hierarchy loss is not a light-theme artefact. By contrast `StatTile`'s caption, `EmptyStateWidget`'s subtitle and `PracticePerformanceCard`'s caption explicitly use `onSurfaceVariant`, and `ListTile` subtitles render `#49454F` in `lesson_list_en_375_light.png`. Meanwhile 72 `bodySmall` call sites across 46 files pass no colour at all and therefore inherit full-strength `onSurface` (nav card, next-up subtitle, plan-summary meta, ...), so a caption is muted or not depending on which widget drew it - and in the nav card the subtitle competes with the title instead of receding.

## Proposed
Widget-level: add one caption style to `AppTheme` (e.g. `AppTheme.captionStyle(context)` = `bodySmall` + `onSurfaceVariant`) and use it for every secondary line; at minimum change `DashboardNavCard`'s subtitle to `onSurfaceVariant` so it matches `StatTile` and `ListTile`. Reserve full-strength `onSurface` for actual body copy, and avoid alpha-blended text colours for captions. No screen layout changes; this is a shared-widget/style change.

## Acceptance
- [ ] Phone 375px: nav card subtitle pixel colour equals the ListTile subtitle colour in the same theme (`onSurfaceVariant`), not `onSurface`
- [ ] Dark 375px: same, and subtitle-to-card contrast still meets WCAG AA (>= 4.5:1)
- [ ] `bodySmall` captions in dashboard/planner/mentor/lessons use one documented style (no uncoloured `bodySmall` left in those trees)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
