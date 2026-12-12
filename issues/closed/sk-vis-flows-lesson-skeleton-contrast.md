# Lesson loading skeleton nearly invisible at animation trough
Status: claimed by codex-study at 2026-12-12T10:38:16Z
Shard: flows
Screenshots:
- build/screenshots/20261212-070141-6dd2d043/lessons_loading_en_375_light.png (375px phone, light)
- build/screenshots/20261212-070141-6dd2d043/lessons_loading_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-070141-6dd2d043/lessons_loading_es_1200_light.png (1200px desktop, es)
Source:
- lib/core/widgets/shimmer_widget.dart (_ShimmerWidgetState, Tween<double>(begin: 0.3, end: 1.0) ~line 33)
- lib/core/widgets/loading_indicator.dart (CardListSkeleton ~lines 51-74)

## Current
The six skeleton cards animate whole-card opacity from 0.3 to 1.0 over `surfaceContainerHighest`. At the trough the card renders #F7F0F8 on #FEF7FF = **1.06:1** (dark ≈1.10:1), so the loading page reads as blank. Even at full opacity it is only **1.23:1**. A semantics "loading" label exists, but the visual state gives no shape hint of what is coming.

## Proposed
Raise the opacity floor (e.g. `begin: 0.55`) or switch to a moving gradient sweep with a brighter base tint (`surfaceContainerHigh`/`outlineVariant`) so the cards stay visible through the whole pulse. Widget-level change in `ShimmerWidget`; keeps it subtle but ≥1.5:1 at the trough.

## Acceptance
- [ ] Phone 375px: skeleton cards visible throughout the pulse (trough contrast ≥1.5:1 in light and dark)
- [ ] Desktop 1200px+: same contrast; no layout/size change to skeleton cards
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (no hardcoded font sizes/colors outside theme roles)
