# Card interior padding is not responsive and differs across screens

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-073342-284d9552/planner_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/utils/responsive.dart (`ResponsiveUtils.cardPadding`: 12 → 16 → 20 → 24 by breakpoint, ~line 58)
- lib/features/dashboard/presentation/dashboard_screen.dart (hard-coded `EdgeInsets.all(16)` card interiors, ~lines 237, 402, 433, 476, 588, 709)
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (`Padding`, ~line 30)
- lib/features/dashboard/presentation/widgets/collapsible_card.dart (uses `ResponsiveUtils.cardPadding`, ~line 38)
- lib/features/planner/presentation/widgets/plan_summary_card.dart (uses `ResponsiveUtils.cardPadding`, ~line 41)

## Current
Card body padding is split between the responsive helper and a hard-coded 16:
`ResponsiveUtils.cardPadding` returns 12 at 375px, 16 at 768px, 20 at 1200px and 24 at 1440px+,
and it is used by 30 files under `lib/` (e.g. `DashboardCard`, `PlanSummaryCard`,
`DailyPlanCard`). Another 50 places hard-code `EdgeInsets.all(16)` inside feature presentation
code, including most dashboard cards and `DashboardNavCard`. As a result the same visual
element (a Card's content inset) is 16px on dashboard cards but 12px on planner cards at 375px,
and 16px versus 20px at 1200px. Within the dashboard itself `DashboardCard` uses the responsive
value while its sibling `DashboardNavCard` uses 16, so card density is inconsistent in one
scroll view as well as across screens.

## Proposed
Widget-level: replace fixed `EdgeInsets.all(16)` in Card interiors with
`ResponsiveUtils.cardPadding(context)` (or introduce a shared `AppCard` wrapper that applies
`Card` + `cardPadding` once and migrate the hand-rolled `Card(child: Padding(...))` call sites to
it). Keep a literal 16 only for non-card spacing (gaps between sections, list separators).
If a denser inset is desired for small cards, add a `cardPadding(context, dense: true)` variant
instead of a per-widget literal, so the token stays in one place.

## Acceptance
- [ ] Phone 375px: card interiors on dashboard and planner both use 12px (no 16px outliers); text inset matches between the two screens in the PNGs
- [ ] Desktop 1200px+: both use 20px (or the documented dense token), no card looks more cramped than its neighbour
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
