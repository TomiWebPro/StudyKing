# Practice FAB floats at the viewport corner instead of the centered content column

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone, reference)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (Scaffold `floatingActionButton`, ~line 1038; `_buildFloatingActionButton`, ~lines 1048-1091; centered body padding, ~lines 1333-1337)
- lib/core/utils/responsive.dart (ResponsiveUtils.flowMaxWidth = 1024, ~line 35)

## Current
The Practice body is capped at 1024px and centered, but the FAB is a Scaffold-level `floatingActionButton`, so it is anchored to the viewport's bottom-right corner. At 1920px the content column ends at x=1472 while the FAB's trailing edge sits at ~1904 (16dp window inset) — roughly 432dp of dead space between the FAB and the cards it starts practice for; at 1200px the gap is ~72dp. On the 375px phone the FAB correctly hugs the 16dp margin, which is the reference behaviour. Because the FAB is the primary action of the screen, its detachment from the content column is visible on every wide golden (practice_screen_en_1200/1440/1920).

## Proposed
Keep the compact FAB (`ConstrainedBox(maxWidth: 360)`) but align it to the centered column: compute `final inset = math.max(0.0, (MediaQuery.sizeOf(context).width - ResponsiveUtils.flowMaxWidth) / 2);` and wrap the FAB in `Padding(padding: EdgeInsetsDirectional.only(end: inset))` (or place it inside the body's centered `Stack` with `AlignmentDirectional.bottomEnd`). Below 1024px the inset is 0, so phone layout is unchanged.

## Acceptance
- [ ] Phone 375px: FAB position, size and label unchanged
- [ ] Desktop 1200/1440/1920px: FAB trailing edge aligns with the centered content column's trailing edge (within 16dp), above the bottom safe area
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
