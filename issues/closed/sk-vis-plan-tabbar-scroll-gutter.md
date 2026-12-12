# Planner tab row drops the screen gutter when it turns scrollable at large text

Status: claimed by codex-study at 2026-12-12T10:38:59Z
Shard: plan
Screenshots:
- build/screenshots/20261212-054715-7585abe5/planner_screen_en_375x1.5_light.png (375px phone, 1.5x text)
- build/screenshots/20261212-054715-7585abe5/planner_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261212-054715-7585abe5/planner_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-054715-7585abe5/planner_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text)
- build/screenshots/20261212-054715-7585abe5/planner_screen_en_1200_light.png (1200px desktop, 1.0x reference)
Source:
- lib/features/planner/presentation/planner_screen.dart (TabBar in `AppBar.bottom`, ~lines 356-378)

## Current
Measured on the current run (PNG is 2x device pixels, values below in dp):

- Phone 375, 1.0x: tabs use `TabBar.fill`, three 125dp slots; the "Plan" label ink is at x≈46..79, centred in its slot, and the label-sized indicator is at x≈45.5..79.
- Phone 375, 1.5x/2.0x: `isScrollable` flips on (`textScaler.scale(16) > 18`) and `tabAlignment` becomes `start`, so the row is packed from the left with only the 4dp `labelPadding` inset: "Plan" ink starts at x≈5.5dp (1.5x) / x≈6dp (2.0x). The AppBar title and every body element sit at the 12dp screen gutter, so the first tab hangs ~8dp to the left of the rest of the screen. At 2.0x the third label is also cut mid-word at the right edge ("Roadmap:", no `s`, no ellipsis; es identical).
- Desktop 1200, 1.0x: three tabs evenly spread, 280dp slots, "Plan"/"Calendar"/"Roadmaps" label centres at 320/600/880dp.
- Desktop 1200, 2.0x: the same text-scale check makes the desktop tab bar scrollable/left-packed: "Plan" starts at x≈186dp and "Roadmaps" ends at ≈568dp, leaving ≈630dp (over half of the tab bar) empty on the right. The same happens at 1.5x.

The `padding: columnInset(...)` only accounts for the centred form column; it is 0 below 840dp, so nothing protects the 4dp label inset on phones, and the `isScrollable` decision ignores the available width entirely.

## Proposed
Widget-level change in `planner_screen.dart`:

1. Keep the screen gutter when scrollable:
   `padding: EdgeInsets.symmetric(horizontal: math.max(ResponsiveUtils.columnInset(context, ResponsiveUtils.formMaxWidth), ResponsiveUtils.screenPadding(context).left))`.
   This is a no-op at 1200px+ (180dp inset) and aligns the first tab with the AppBar title (12dp at xs, 16dp at sm) on phones/tablets.
2. Only go scrollable when the labels actually do not fit instead of on text scale alone. Minimum fix: gate it to mobile, `isScrollable: MediaQuery.textScalerOf(context).scale(16) > 18 && ResponsiveUtils.breakpointOf(context).isMobile` (desktop keeps `fill` and the evenly spread tabs at every text scale). Better: measure the three scaled label widths with a `TextPainter` against the tab bar width and set `isScrollable`/`tabAlignment` from that.

## Acceptance
- [ ] Phone 375px at 1.0x/1.5x/2.0x: the first tab label starts on the same gutter as the AppBar title (12dp), in `en` and `es`; a label is never cut mid-word without an ellipsis or a scroll affordance.
- [ ] Desktop 1200px+ at 1.0x/1.5x/2.0x: the three tabs stay evenly spread across the form column (no half-empty tab bar).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the planner goldens).
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
