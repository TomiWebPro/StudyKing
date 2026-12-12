# Text theme collapses five Material role pairs onto the same font size

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:49Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375_light.png (375px phone; the only golden rendered with AppTheme)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone; screen title vs KPI values)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375px phone; KPI values in titleLarge)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone; welcome text in titleLarge)
Source:
- lib/core/theme/app_theme.dart (createTextTheme ~lines 8-26)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (headlineMedium bold title, ~line 25)
- lib/core/widgets/stat_tile.dart (AppTheme.kpiStyle -> titleLarge, ~line 33)
- lib/features/dashboard/presentation/widgets/summary_row.dart (SectionHeader titleMedium, ~line 30)
- lib/features/mentor/presentation/mentor_screen.dart (welcome text titleLarge, ~line 1058)

## Current
`AppTheme.createTextTheme` maps several distinct Material 3 roles to the same font size:
`displaySmall == headlineLarge` (1.75x), `headlineMedium == titleLarge` (1.5x),
`headlineSmall == titleMedium` (1.25x), `bodyLarge == bodyMedium` (1.0x) and
`bodySmall == labelLarge` (0.875x). Call sites then
pick roles by habit: the dashboard header uses `headlineMedium`, KPI values use
`titleLarge`, section headers use `titleMedium` and the mentor welcome uses `titleLarge`.
Because two of those roles resolve to the same size, a screen title and a KPI number can
render at the same size and the hierarchy only survives through bold weight or color.
The heatmap golden is the only image in this run rendered with AppTheme; the remaining
screen goldens currently render stock Material (tracked separately by
`sk-vis-system-golden-fixtures-stock-theme`), so they cannot show the collision either way.

## Proposed
Theme-level: make the scale strictly monotonic and document the ratios in a comment
table, e.g. display `3.0 / 2.5 / 2.0`, headline `1.75 / 1.5 / 1.375`, title
`1.25 / 1.125 / 1.0`, body `1.0 / 0.9375 / 0.875`, label `0.875 / 0.75 / 0.625`
(tune the exact numbers so `titleLarge` stays larger than `titleMedium` section headers and
smaller than `headlineMedium` screen titles). No widget call site needs to change; the
existing weights and colors keep working. This is separate from
`sk-vis-widgets-section-header-type-scale-fragmented`, which unifies which role the
headers pick - that fix cannot restore hierarchy while two roles share a size.

## Acceptance
- [ ] Phone 375px: on a screen rendered with AppTheme, a headlineMedium title is visibly larger than a titleLarge KPI, which is larger than a titleMedium section header; bodyLarge is larger than bodyMedium
- [ ] Desktop 1200px+: the same ordering holds with the desktop font size; no two TextTheme roles share a fontSize (unit test asserting pairwise-distinct sizes)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
