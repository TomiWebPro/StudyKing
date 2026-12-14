# Mentor retry banner: band and text ignore the content gutter (16px misaligned at desktop)

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-023228-43d2586f/mentor_retry_en_375_light.png (375px phone)
- build/screenshots/20261214-023228-43d2586f/mentor_retry_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-023228-43d2586f/mentor_retry_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildRetryBanner, ~lines 1085-1121)
- lib/features/mentor/presentation/mentor_screen.dart (throttle banner, same pattern, ~lines 836-871)
- lib/core/utils/responsive.dart (ResponsiveUtils.paddedFormWidth ~49, screenPadding ~97)

## Current
The inline retry band is a `Container(width: double.infinity, padding: 16)`. Its parent column is capped at `paddedFormWidth` (904 px at 1200 px viewport), but the band's inner padding is a fixed 16 px instead of the screen gutter, so:
- At **1200 px** the errorContainer fill spans x=148..1052 logical (measured from the 2x PNG: pixels 296..2103), i.e. the whole 904 px padded column, while the app bar, chat bubbles and composer sit on the 840 px column at x=180..1020. The band is 64 px wider than the app bar, and its icon/message/Retry start at x=164 - 16 px left of every other content element.
- At **375 px** the band is full-bleed (x=0..375) with 16 px text inset, while content uses the 12 px xs gutter (4 px misalignment).
The same fixed-16 inset is used by the throttling band, so the two inline status bands share neither the content gutter nor a true edge-to-edge alignment - they sit in between.

## Proposed
Widget-level change in `mentor_screen.dart` (no geometry change to the message list or composer):
- Pick one gutter rule for inline bands and apply it to both `_buildRetryBanner` and the throttle banner:
  - Option A (minimal): wrap the band in `Padding(padding: ResponsiveUtils.screenPadding(context))` and set the band's inner horizontal padding to 0, so the fill is 840 px and its text starts exactly at x=180.
  - Option B: make the band truly full-bleed (span the viewport) and inset its Row with `ResponsiveUtils.centeredPadding(context, ResponsiveUtils.screenPadding(context), ResponsiveUtils.formMaxWidth)` so the text still starts at x=180 on every width.
- Keep `errorContainer`/`surfaceContainerHighest` colours, the 48 px minimum Retry touch target, and the existing semantics (liveRegion, button, onTap).

## Acceptance
- [ ] Phone 375px: band text/icon starts at the same x as chat bubble content (12 px gutter), or the band is full-bleed with text at the gutter
- [ ] Desktop 1200px+: band fill is either 840 px aligned with the app bar or full-bleed; text/icon/Retry start at x=180, not x=164
- [ ] Spanish 1200px: same alignment; no text clipping in the band
- [ ] Retry button keeps ≥48 px height and the retry banner semantics (liveRegion, button, hasTapAction) unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (theme colour roles, no hardcoded colours, Riverpod overrides in tests)
