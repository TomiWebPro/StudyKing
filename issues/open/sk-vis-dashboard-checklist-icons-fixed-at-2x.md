# Checklist step tile, glyph and chevron never scale while step text doubles at 2.0x

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_375_light.png (375px phone, 1.0x)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_375x1.5_light.png (375px phone, 1.5x)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_es_375x2.0_light.png (375px phone, es, 2.0x)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_1200x2.0_light.png (1200px desktop, 2.0x)
Source:
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (leading tile `Container(width: 48, height: 48)` ~lines 221-244; `Icon(item.icon)` without size ~lines 236-243; trailing `DirectionalChevron` without size ~lines 360-365)
- lib/core/utils/responsive.dart (`ResponsiveUtils.iconSize` clamps base..base*1.5, ~line 59)

## Current
Measured from the PNGs, the first step's leading tile is 96x96 device px (48x48 dp) and its glyph ink is 40x40 px with exactly 1084 ink px at 1.0x, 1.5x and 2.0x - pixel-identical at every scale - while `titleSmall`/`bodySmall` double to roughly 28/24sp at 2.0x. The trailing `DirectionalChevron(color: ...)` passes no `size`, so it stays at the 24dp default too. This dashboard card is the only one that ignores the app's own clamp policy: `SectionHeader` (~line 47), `DashboardNavCard` (~line 48) and the `SummaryRow` tiles all go through `ResponsiveUtils.iconSize`, and the nav-card icon measurably grows 1.51x (57x46 -> 86x70 px) at 2.0x. At 2.0x the checklist icon column therefore reads half-size against the text, and the 48dp box becomes a small badge in a much taller row.

## Proposed
Widget-level change in `empty_dashboard_checklist.dart` only: derive a clamped scale, e.g. `final iconScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5);`, size the leading tile `48 * iconScale` (48 -> 72dp), the glyph via `ResponsiveUtils.iconSize(context, AppIconSize.action)`, and pass the same clamped size to the trailing `DirectionalChevron` and the hint icon. Keep the 16dp gap, the 3/4dp highlight padding and the `IntrinsicHeight` row layout unchanged; do not scale beyond 1.5x so the text column on 375px keeps its width.

## Acceptance
- [ ] Phone 375px at 2.0x: leading tile >= 64dp and glyph >= 28dp (>= 1.4x of their 1.0x values) in en and es, with no overflow stripes and no step title ellipsized
- [ ] Phone 375px at 1.0x: pixel-identical to the current 1.0x golden
- [ ] Desktop 1200px+ (1.0x and 2.0x): both checklist columns keep equal heights; tile scales by the same clamp
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
