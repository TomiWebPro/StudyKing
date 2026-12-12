# Planner tab bar spans the full window while the form column is capped at 840px on desktop

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_768_light.png (768px tablet, for comparison)
Source:
- lib/features/planner/presentation/planner_screen.dart (TabBar inside AppBar.bottom, ~line 338)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (centeredPadding, ~line 248)
- lib/core/utils/responsive.dart (ResponsiveUtils.formMaxWidth = 840, ~line 34)

## Current
At 1920px the three tabs (Study Planner / Calendar / Roadmaps) are each stretched to roughly a third of the whole window (~640px wide), and their underline/indicator follows that full width. Directly below, the planner form is a centered column capped at 840px (about 540px of empty margin on each side). The tab bar and the content it controls therefore sit on two different horizontal grids. At 768px the same mismatch is visible at a smaller scale.

## Proposed
Widget-level fix in `planner_screen.dart`: keep the `TabBar` as `AppBar.bottom`, but wrap it so it shares the body's grid on `md`/`lg` widths:

```dart
bottom: PreferredSize(
  preferredSize: const Size.fromHeight(kTextTabBarHeight),
  child: Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: ResponsiveUtils.formMaxWidth),
      child: TabBar(/* existing controller/tabs */),
    ),
  ),
),
```

Keep `isScrollable: ResponsiveUtils.breakpointOf(context).isXs` unchanged so the phone layout (and its es clipping fix) is untouched. Alternatively, if the tab bar is intended to be a global navigation element, then raise `StudyPlanTab`'s cap instead — but the two must agree.

## Acceptance
- [ ] Phone 375px: tab bar unchanged (still scrollable at xs, es labels unaffected)
- [ ] Desktop 1200px+: tab row and its indicator are aligned with the 840px content column (same left/right edges as the form)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
