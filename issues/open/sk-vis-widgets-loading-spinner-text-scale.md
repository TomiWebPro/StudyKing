# LoadingIndicator spinner ignores text scale, so the label overtakes it at 2.0x

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-090507-62c22228/loading_indicator_en_375_light.png (375px phone, 1.0x text)
- build/screenshots/20261214-090507-62c22228/loading_indicator_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-090507-62c22228/loading_indicator_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/loading_indicator.dart (LoadingIndicator.build, ~lines 31-46 - `SizedBox.square(dimension: ResponsiveUtils.loadingSize(context))` inside `FittedBox(fit: BoxFit.scaleDown)`, message in `bodyMedium`)
- lib/core/utils/responsive.dart (ResponsiveUtils.loadingSize, ~lines 35-37 - only looks at the width breakpoint: 36 phone / 48 tablet)

## Current

The spinner's dimension comes only from the width breakpoint and never from `MediaQuery.textScalerOf(context)`, while the message text does scale. Measured on this run's 375px goldens: the ring's ink is exactly 80 device px wide (74 px tall) at both 1.0x and 2.0x, but the "Loading..." label grows from 132x28 to 257x57 device px (about 1.95x wide, 2.04x tall). The spinner:label ink-height ratio therefore drops from ~2.6:1 at 1.0x to ~1.3:1 at 2.0x - at large text the label visually dominates the spinner instead of the other way round. The `FittedBox(scaleDown)` can only shrink the ring, never grow it, so nothing recovers the hierarchy. This is a shared-widget issue: every centered loading state inherits it.

## Proposed

Widget-level change in `loading_indicator.dart`/`responsive.dart`: scale the spinner with text using the same clamped rule the app already uses for icons - `MediaQuery.textScalerOf(context).scale(base).clamp(base, base * 1.5)` - so 36dp becomes up to 54dp at 2.0x (48dp becomes up to 72dp), or alternatively cap the message style at `labelMedium`/`bodySmall` when text scale is large. Keep the 16dp gap, the centered column, the `Semantics(liveRegion: true)` wrapper and the 36/48 breakpoint sizes at 1.0x unchanged.

## Acceptance

- [ ] Phone 375px at 2.0x: the ring is at least 1.5x its 1.0x ink size and the spinner:label ink-height ratio stays >= 2:1 (currently 1.3:1)
- [ ] Phone 375px at 1.0x and desktop 1200px: spinner size, 16dp gap and label style unchanged
- [ ] No clipping when the scaled ring plus label exceed the available height (FittedBox still guards)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
