# Dashboard loading skeleton is nearly invisible (1.25:1 light / 1.66:1 dark)

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261213-023013-62cd9a06/dashboard_loading_en_375_light.png (375px phone, light)
- build/screenshots/20261213-023013-62cd9a06/dashboard_loading_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-023013-62cd9a06/dashboard_loading_en_1200_light.png (1200px desktop, light)
- build/screenshots/20261213-023013-62cd9a06/dashboard_loading_es_375_light.png (375px phone, es)
Source:
- lib/core/widgets/loading_indicator.dart (CardListSkeleton ~line 55, `color: colors.outlineVariant` ~line 78)
- lib/core/widgets/shimmer_widget.dart (_ShimmerWidgetState opacity Tween 0.65→1.0 ~lines 34-38, `Opacity` applied ~line 74)
- lib/features/dashboard/presentation/dashboard_screen.dart (DashboardScreen.loadingSkeleton ~line 48, used by `showSkeleton` ~line 237)

## Current

The dashboard loading state renders `CardListSkeleton(heights: [150, 260, 88, 88])`, whose blocks are filled with `colorScheme.outlineVariant` and then wrapped in an `Opacity` that animates 0.65→1.0. Measured from the PNGs: the block fill is #D7E3DE on the #F7F9F6 page background = **1.25:1** in light mode, and #2F4344 on #101C1E = **1.66:1** in dark mode. `outlineVariant` is a border/divider token, and the opacity multiplier only lowers it further: even at the brightest animation phase the light-mode fill is ~#C6D7D1 ≈ 1.4:1. The loading page therefore reads as an almost blank screen with a faint blob, well below the 3:1 non-text UI contrast guideline (and below the 1.5:1 intermediate bar used by the earlier flows-shard skeleton-contrast issue).

## Proposed

Widget-level change in `loading_indicator.dart`/`shimmer_widget.dart`: stop using `outlineVariant` as a fill under an opacity animation. Give the skeleton a dedicated fill with real separation from the page background in both themes, e.g. `colorScheme.surfaceContainerHighest` plus a 1px `colorScheme.outlineVariant` border, or animate the color between two surface tones instead of animating opacity. Target ≥3:1 for the skeleton shape against the page background in light and dark, while staying visually subtle. Do not hardcode colors outside theme roles. No layout/size changes to the skeleton blocks.

## Acceptance
- [ ] Phone 375px: skeleton blocks measure ≥3:1 contrast against the page background in light and dark (currently 1.25:1 / 1.66:1)
- [ ] Desktop 1200px+: same contrast; block count, heights and spacing unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (theme roles only, no hardcoded colors, hand-written fakes in widget tests)


## Gate verdict

**BLOCKED.** The desktop acceptance requires the contrast change to preserve the skeleton block count, heights, and spacing. At `HEAD`, `dashboard_screen.dart:48,237–239` renders `CardListSkeleton(heights: [150, 260, 88, 88])`. In the reviewed checkout, `dashboard_screen.dart:231–261` replaces that layout with `SummaryRow.loading()`, an Export card, and a 155px desktop focus skeleton before the remaining card skeletons. The same checkout contains unrelated changes in `lib/core/data/database_migration.dart` and `test/core/data/database_migration_test.dart`, which the gate's `git add lib test` would stage.

Apply the theme-based shimmer fill to the existing `CardListSkeleton` while preserving `[150, 260, 88, 88]` and its spacing. Hand off that contrast change and its focused tests in isolation from the dashboard layout and migration diffs. Extend the dashboard loading check to verify those dimensions and capture the skeleton after scrolling into view at 1200px in both themes.

Scoped `flutter analyze` reported `No issues found!`. All 140 scoped widget tests, 42 dashboard golden tests, and four dashboard loading-state golden tests passed. The shimmer widget test verified at least 3:1 contrast at 375px and 1200px in both themes.
