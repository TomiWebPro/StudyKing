# KPI tiles have two card anatomies: per-metric MetricCard vs grouped StatTiles in one Card

Status: claimed by codex-study at 2026-12-12T10:38:20Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-095340-7df992a5/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-095340-7df992a5/summary_row_en_375_light.png (375px phone, reference)
- build/screenshots/20261212-095340-7df992a5/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-095340-7df992a5/summary_row_en_1200_light.png (1200px desktop, reference)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSummaryRow ~1115-1140; _buildActivitySection ~1156-1183)
- lib/core/widgets/metric_card.dart (MetricCard, ~24-43)
- lib/core/widgets/stat_tile.dart (StatTile.group, ~28-45)
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow, ~62-113)
- lib/features/sessions/presentation/widgets/session_analytics.dart (~112-145)
- lib/features/subjects/presentation/widgets/subject_stats_tab.dart (~345)

## Current

The same KPI-tile role is rendered two incompatible ways. Dashboard summary, session analytics, subject stats, focus summary and practice performance use `MetricCard` - one `GradientContainer` card per KPI containing a `StatTile`, arranged by `ResponsiveUtils.cardRows` (2 columns on phone, 5 on lg). Practice's own KPI bands instead build `Card > Padding > StatTile.group([...3 tiles...])` twice: three numbers share one flat card, and `StatTile.group` falls back to a Column at large text scale. At 375px that means the dashboard shows a 2-column grid of separate tinted cards while practice shows one flat card with three columns; the two screens disagree on card count, tinting, and breakpoint behavior for identical stats. This is card anatomy only - number formatting is covered separately by sk-vis-widgets-kpi-percent-precision.

## Proposed

Consolidate on one anatomy. Either (a) migrate practice's two KPI bands to `MetricCard` inside the same `ResponsiveUtils.cardRows` grid used by the dashboard, or (b) if the grouped band is intentional, extract it into a shared `KpiBand` widget next to `MetricCard` and document when each variant is used (then adopt it consistently). Keep all labels, values and `formatPercent`/`formatCompactNumber` calls unchanged. Widget-level scope; no screen redesign.

## Acceptance
- [ ] Phone 375px: practice KPI tiles use the same documented card anatomy as the dashboard summary; labels do not clip at 1x or 2x text scale
- [ ] Desktop 1200px+: same anatomy and column behavior at the lg breakpoint
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
