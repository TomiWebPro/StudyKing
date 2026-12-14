# Practice KPI rows stay 2-up at 768px and strand their third tile full-width

Status: open
Shard: flows
Screenshots:
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261214-063017-15273ab8/practice_screen_es_768_light.png (768px tablet, es)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_768_dark.png (768px tablet, dark)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_375_light.png (375px phone, reference)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_1200_light.png (1200px desktop, reference)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (PracticeScreen._metrics, ~lines 1148-1152; _buildSummaryRow ~1126-1146; _buildActivitySection ~1186-1205)
- lib/core/utils/responsive.dart (ResponsiveUtils.cardRows, ~lines 70-92; breakpointOf ~lines 27-33)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (PracticeModeGrid column computation, ~lines 102-112)

## Current

At 768px (`ScreenBreakpoint.sm`) `_metrics` passes
`columns: ResponsiveUtils.breakpointOf(context).isLg ? 3 : 2`, so each
three-tile KPI group (Questions Today / Due for Review / Subjects and
Accuracy / This Week / Current Streak) renders as two ~362dp cards followed
by one ~736dp full-width card: `cardRows` gives the final row every remaining
column. Measured from `practice_screen_en_768_light.png`, each KPI card's
content (icon, number, label) occupies only ~110dp of its 362dp card, hugging
the left edge, while the third card is twice as wide as its siblings. Directly
below, `PracticeModeGrid` computes 4 columns at the same 768px width
(`((736 + 12) / (160 + 12)).floor()`), so the screen mixes half-empty 2-up
metrics with dense 4-up mode cards. The same KPI groups are already a single
3-up row at 1200px, so 768px is the only width with this mismatch. Appears in
en and es, light and dark.

## Proposed

Screen-level change in `practice_screen.dart`: derive the metric column count
from the breakpoint instead of only `isLg` - keep 2 columns at `xs` (375px)
and use 3 at `sm`/`md`/`lg` (768/1200/1920px). With three tiles and three
columns every KPI group becomes one row of equal cards at 768px, matching the
mode grid's density; the 1200px+ layout is unchanged. If the remaining space
inside each card still reads as empty at `sm`, add an `alignment` parameter to
`MetricCard`/`StatTile` (default: current start alignment) and opt into
centered content from this screen only, so other MetricCard consumers are not
affected.

## Acceptance

- [ ] Phone 375px: KPI groups keep the current 2-up layout; values and labels do not clip or overflow at 1.0x/1.5x/2.0x in en and es.
- [ ] Tablet 768px: each three-tile KPI group renders as one row of three equal-width cards, none spanning two columns, and the metric row's density is consistent with the 4-up Practice Modes grid below.
- [ ] Desktop 1200px+ and 1920px: layout unchanged (one row of three).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
