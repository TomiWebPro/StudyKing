# DashboardCard double-pads its body, so section headers and metric tiles don't share a left edge

Status: claimed by codex-dec13 at 2026-12-13T00:22:53Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-205653-e33ccc09/summary_row_en_1200x1.0_light.png (1200px desktop)

Source:
- lib/features/dashboard/presentation/widgets/collapsible_card.dart (DashboardCard applies `Padding(padding: ResponsiveUtils.cardPadding(context))` to every body, ~lines 68-76)
- lib/core/widgets/metric_card.dart (MetricCard wraps content in `GradientContainer(padding: cardPadding)` again, ~lines 29-40)
- lib/features/dashboard/presentation/widgets/summary_row.dart (SectionHeader followed by a grid of MetricCards, ~lines 69-123)
- lib/features/dashboard/presentation/dashboard_screen.dart (SummaryRow is the `body` of a DashboardCard, ~line 250)

## Current

`DashboardCard` already pads its body by `cardPadding` (12 at xs, 20 at lg), then each `MetricCard` pads itself by `cardPadding` again (plus a 1px gradient border). In the Summary golden the "Summary" section header sits one full `cardPadding` to the left of the first tile's icon: 20dp at 1200, 12dp at 375. The same nesting appears in weak_areas_card, workload_card, due_reviews_card, topic_breakdown_card, learning_insights_card and mastery_remaining_lessons_card, so as those cards scroll into view their headers no longer line up with neighbouring cards' content.

## Proposed

Give each card exactly one padding owner:

- Preferred: let `MetricCard` accept an `EdgeInsetsGeometry padding` (default `cardPadding`) and pass `EdgeInsets.zero` when it is hosted inside a `DashboardCard`; keep the gradient border.
- Alternatively: remove `DashboardCard`'s padding for bodies that manage their own inset (add a `padded: false` flag), and standardise the affected cards.
- Do not change the outer card margin; only the interior inset.

Scope: widget-level (`MetricCard`/`DashboardCard`) plus per-card call-site cleanup. No colour or layout redesign.

## Acceptance

- [ ] Phone 375px: Summary header and first metric tile share the same left edge (12dp from the card edge, once)
- [ ] Desktop 1200px+: same shared left edge at 20dp; no card content touches the card boundary
- [ ] All DashboardCard-hosted widgets use a single padding owner (no `cardPadding` applied twice on one path)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
