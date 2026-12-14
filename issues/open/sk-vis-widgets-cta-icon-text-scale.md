# CTA button icons stay at the 18dp default while their labels scale to 2.0x

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-034257-3f02c61b/lessons_error_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-034257-3f02c61b/practice_empty_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-034257-3f02c61b/overlay_catchUp_en_375x2.0_light.png (375px phone, 2.0x text)
Source:
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, `FilledButton.icon` ~lines 65-77, bare `Icon(Icons.refresh)` ~line 72, fixed 20dp spinner ~lines 68-71)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, `FilledButton.icon` ~lines 65-69, bare `Icon(actionIcon)` ~line 67)
- lib/features/planner/presentation/widgets/catch_up_sheet.dart (CatchUpSheet, action buttons ~lines 71-106)

## Current
The shared CTA buttons pass a bare `Icon(...)` (no size) into `FilledButton.icon` / `ElevatedButton.icon` / `OutlinedButton.icon`, so the icon renders at the Material 3 button default of 18dp no matter what text scale is active; only the label scales. At 2.0x the label line box is ~44dp (32sp `bodyLarge`) next to an 18dp glyph, so in `lessons_error_en_375x2.0_light.png` the Retry refresh icon is dwarfed by the word "Retry", in `practice_empty_en_375x2.0_light.png` the empty-state action icon is equally small beside its label, and in `overlay_catchUp_en_375x2.0_light.png` all three strategy icons (refresh/date_range/restart_alt) stay 18dp beside 2x labels. The retrying branch is worse: its `LoadingIndicator` is pinned to a 20dp square. At 1.0x the 18dp icon is proportionate to the 16sp label, so the defect only appears at large text scale.

## Proposed
Introduce one shared helper (e.g. `lib/core/utils/button_icon.dart` -> `double scaledButtonIconSize(BuildContext context)` returning `MediaQuery.textScalerOf(context).scale(18).clamp(18, 28)`) and apply it to every CTA icon: set `style` `iconSize` on the button (or pass `size:` to the `Icon`) in `ErrorRetryWidget` (refresh icon and the retrying spinner square), `EmptyStateWidget` (action icon) and `CatchUpSheet` (all three actions). Cap at 28dp so the 2x button does not grow beyond its label line box; keep labels, colors, widths (320dp CTA column) and semantics unchanged. Widget-level scope shared across the three surfaces.

## Acceptance
- [ ] Phone 375px at 2.0x: each CTA icon scales with its label (18dp base, capped at 28dp) and stays vertically centered; no overflow in the 320dp CTA column
- [ ] Desktop 1200px+: 1.0x icons unchanged at 18dp; 2.0x icons hit the same cap
- [ ] Retrying spinner scales with the same helper instead of a fixed 20dp square
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
