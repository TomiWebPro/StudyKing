# SummaryRow goldens are 24dp wider per card than the widget ever gets in the app

Status: claimed by codex-study at 2026-12-12T10:38:15Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-064817-62c88600/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261212-064817-62c88600/summary_row_es_375_light.png (375px phone, es)
- build/screenshots/20261212-064817-62c88600/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-064817-62c88600/summary_row_en_1200_dark.png (1200px desktop, dark)
Source:
- test/features/dashboard/presentation/widgets/summary_row_golden_test.dart (visualMatrix call, ~lines 37-46)
- test/helpers/visual_goldens.dart (visualApp, ~lines 20-37)
- lib/features/dashboard/presentation/dashboard_screen.dart (SummaryRow inside DashboardCard, ~lines 234-245)
- lib/features/dashboard/presentation/widgets/collapsible_card.dart (DashboardCard padding, ~lines 68-75)
- lib/core/utils/responsive.dart (screenPadding, ~lines 84-96)

## Current
`visualApp` renders the widget in a bare `Scaffold(body: child)`, so the
summary-row PNGs show the section flush to the canvas edge. In the app
`SummaryRow` is inside `DashboardCard`, which itself sits inside the
dashboard's `screenPadding` gutter, so its real width is 48dp narrower at
375px and 120dp narrower at 1200px:
- 375px: golden card 183.5dp (inner 157.5dp), production (375-24-24-8)/2 =
  159.5dp (inner 133.5dp) - 18% more text width than reality.
- 1200px: golden card 224dp (inner 182dp), production (1120-40-80)/5 =
  200dp (inner 158dp) - 15% more text width than reality.
The golden also composites the KPI gradient cards on the bare scaffold
surface (`#FEF7FF` light / `#151218` dark) instead of the Card surface
(`#E7E0E8` light / `#37343A` dark, measured from dashboard_screen PNGs), so
contrast and label wrapping at 1.5x/2x are evaluated against a surface that
does not exist in the app.

## Proposed
Test-level fix, no production UI change: in `summary_row_golden_test.dart`,
wrap the fixture in the production chrome before calling `visualApp`, e.g.
`Padding(padding: ResponsiveUtils.screenPadding(context-locale-independent),
child: Card(child: Padding(padding: ResponsiveUtils.cardPadding(...),
child: SummaryRow(...))))` - or simply golden the `DashboardCard` body as it
is composed in `dashboard_screen.dart`. Use the same breakpoint-driven
paddings as production (12dp at 375, 20dp at 1200 inside a 40dp screen
gutter) and regenerate the summary-row baselines. The nav-card and heatmap
goldens have the same full-bleed setup and should get the same treatment
(the heatmap already has an 8dp pad that does not match the card).

## Acceptance
- [ ] Phone 375px: golden card width equals the production 159.5dp and the background is the Card surface, so the 2x text sweep exercises the real 133.5dp inner width
- [ ] Desktop 1200px+: golden card width equals the production 200dp inside the 40dp gutter; dark theme uses the dark Card surface
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (golden placement conventions, hand-written fixtures, i18n rules)
