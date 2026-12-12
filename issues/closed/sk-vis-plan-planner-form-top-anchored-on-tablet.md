# Planner creation form hugs the top on tablet portrait, leaving over half the screen empty

Status: claimed by codex-study at 2026-12-12T10:38:58Z
Shard: plan
Screenshots:
- build/screenshots/20261212-074956-6e6c7202/planner_screen_en_768_dark.png (768px tablet portrait, dark)
- build/screenshots/20261212-074956-6e6c7202/planner_screen_es_768_light.png (768px tablet portrait, es)
- build/screenshots/20261212-074956-6e6c7202/planner_screen_en_1200x1.0_dark.png (1200px desktop reference, centered)
- build/screenshots/20261212-074956-6e6c7202/planner_screen_en_375x1.0_light.png (375px phone reference)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (build, `Center` guarded by `!breakpointOf(context).isMobile`, ~lines 257-262)
- lib/core/utils/responsive.dart (ScreenBreakpoint / smMax 840 / isMobile, ~lines 5-33)

## Current
Measured from the current goldens (values in dp, PNGs are 2x device pixels): the empty-plan creation form block (heading → Generate button) sits at
- 375x800: y 121.5–520.5, top-aligned right under the tabs; 279.5dp empty below
- 768x1024: y 125.5–467.5, top-aligned; 556.5dp (54% of the screen) empty below
- 1200x800: y 232.5–614.5, vertically centered (232.5dp above / 185.5dp below)
- 1440x900: y 282.5–664.5 (282.5 / 235.5)
- 1920x1080: y 372.5–754.5 (372.5 / 325.5)

The alignment strategy flips exactly at the 840dp `smMax` breakpoint: below it the form hugs the top; at or above it the form is centered. A 768-wide tablet in portrait falls in the top-aligned branch and shows a half-empty screen, even though it is wide enough for the same 840dp-capped form that desktop centers.

## Proposed
Screen-level change in `StudyPlanTab.build`: make the vertical placement consistent. Recommended: gate the top-aligned `CustomScrollView` branch on `breakpointOf(context).isXs` instead of `isMobile`, so from `sm` upward the form uses the existing `Center(child: SingleChildScrollView(...))` path. Keep the phone (`xs`) top-aligned so a short form is not pushed into the middle of a phone screen, and keep `centeredPadding` untouched (the 840dp horizontal cap already applies). No layout changes elsewhere; when a plan exists the current scrollable branch is unaffected.

## Acceptance
- [ ] Tablet 768x1024: the form block is vertically centered in the tab body with roughly equal empty margins above and below, no overflow or clipping; the Generate button stays fully visible.
- [ ] Phone 375px: unchanged - top-aligned under the tabs, days/hours fields stacked, no clipped labels in `en` or `es`.
- [ ] Desktop 1200/1440/1920: unchanged - form column at most 840dp, centered horizontally and vertically.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the planner goldens)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
