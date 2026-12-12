# Tab bar labels outgrow the AppBar title at large text scale

Status: claimed by codex-study at 2026-12-12T10:38:59Z
Shard: plan
Screenshots:
- build/screenshots/20261212-100308-c0571aa0/planner_screen_en_375x2.0_light.png (375px phone)
- build/screenshots/20261212-100308-c0571aa0/planner_screen_es_375x2.0_light.png (375px phone, es)
- build/screenshots/20261212-100308-c0571aa0/planner_screen_en_1200x2.0_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/planner_screen.dart (ScreenAppBar bottom: TabBar, ~line 356)
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar, ~line 30)

## Current
At textScale 2.0 the Material AppBar clamps its toolbar text to 1.34x
(`_kMaxTitleTextScaleFactor`), but the TabBar passed as `ScreenAppBar.bottom`
is not clamped and renders at the full 2.0x. Measured at 375px (en and es)
and 1200px (en): the 56dp toolbar band is pixel-identical between the 1.5x
and 2.0x goldens (0 differing pixels), while the tab band directly below
changes (~17k-19k differing pixels at 2x). The tab labels
("Plan / Calendar / Roadmaps") end up visually larger than the screen title
"Study Planner", inverting the intended hierarchy.

## Proposed
Give the app-bar region one coherent text-scale policy. Simplest widget-level
fix: in `ScreenAppBar` wrap `bottom` in
`MediaQuery.withClampedTextScaling(maxScaleFactor: 1.34, child: bottom!)`
so the tab bar matches the toolbar's own clamp for every screen that passes a
bottom. Alternative if tab labels should keep full accessibility scaling:
move the `TabBar` out of the AppBar into the body (top of `TabBarView`), where
2.0x scaling is not visually subordinate to the clamped title. Keep the
current `isScrollable` / `TabAlignment.start` behaviour at large scale, and do
not clamp the body content.

## Acceptance
- [ ] Phone 375px: at textScale 2.0 (en and es) the header uses a single scale - tab label size does not exceed the AppBar title size - and no tab label ("Plan/Calendar/Roadmaps") is clipped
- [ ] Desktop 1200px+: same check on planner_screen_en_1200x2.0_light.png and the es variant
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
