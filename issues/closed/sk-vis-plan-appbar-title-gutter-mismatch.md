# Planner AppBar title keeps a 16dp inset while the body gutter becomes 32dp at ≥1200px

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_768_light.png (768px tablet, reference where the edges agree)
Source:
- lib/features/planner/presentation/planner_screen.dart (AppBar, ~lines 279-356; no `titleSpacing`/`actionsPadding` set)
- lib/core/utils/responsive.dart (ResponsiveUtils.screenPadding, ~lines 53-65; centeredPadding, ~lines 38-51)

## Current
The AppBar keeps the Material default 16dp title inset at every width, while the body gutter is responsive: 16dp at 768 and 32dp at 1200/1440/1920 (`ScreenBreakpoint.lg`). Measured on the current goldens (2x device pixels): the "Study Planner" title starts at x≈33-34px (16.5-17dp) in all variants, while the first body content starts at x≈63-66px (31.5-33dp) at 1200, 1440 and 1920 - a consistent ~16dp mismatch. At 768 both edges sit at x≈32-34px, so the misalignment appears only at the `lg` breakpoint. Spanish shows the same geometry ("Planificador de Estudio"). When actions exist (`_PlanSwitcher`, overflow menu), the right side has the same problem in reverse.

## Proposed
Widget-level fix in `planner_screen.dart`: give the AppBar the same horizontal gutter as the body, e.g.

```dart
final gutter = ResponsiveUtils.screenPadding(context).left;
...
appBar: AppBar(
  titleSpacing: gutter,
  actionsPadding: EdgeInsets.only(right: gutter),
  ...
)
```

(If `actionsPadding` is unavailable on the Flutter version in use, keep the default actions inset but still fix `titleSpacing`.) This aligns the title with the page content at every breakpoint and leaves the tab bar (`AppBar.bottom`) untouched - the tab-bar/840px mismatch is tracked separately in `sk-vis-plan-planner-tabbar-full-bleed-desktop.md`.

## Acceptance
- [ ] Phone 375px: title position is unchanged or moves at most 4dp (no visual regression)
- [ ] Desktop 1200px+: the title's left edge matches the body content's left edge (±1dp) in en and es, light and dark; same on the right for action icons when a plan exists
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the planner goldens)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
