# ErrorRetryWidget wraps its actions in the wrong order and widths at phone width in es

Status: claimed by codex at 2026-12-12T19:12:44Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-174926-d35d279e/mentor_error_en_375_light.png (375px phone)
- build/screenshots/20261212-174926-d35d279e/mentor_error_es_375_light.png (375px phone)
- build/screenshots/20261212-174926-d35d279e/mentor_error_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-174926-d35d279e/mentor_error_es_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, `Wrap` with `secondaryAction` before the retry `FilledButton.icon` ~lines 61-81)

## Current
The two-action error row has no stable layout. In en at 375 the outlined secondary ("Go to Settings") and the filled Retry sit on one row (about 284dp total). In es at the same 375 width the `Wrap` reflows: the outlined button (186dp) takes the first run and Retry (140dp) drops to a second run, making the error surface about 110px taller. At 2x it always stacks, and at 1200 es it is one row again. Because `secondaryAction` is the first child of the `Wrap`, the primary action lands *below* the secondary whenever the row wraps, and the secondary is 1.3-1.8x wider than the primary in every case. The layout is locale- and scale-dependent even though the widget receives the same content.

## Proposed
Widget-level fix in `error_retry_widget.dart`:
- Put the primary retry `FilledButton.icon` first in the `Wrap` children so reading order stays primary-first when the row wraps.
- Give both actions one width contract instead of intrinsic widths, e.g. wrap each in `ConstrainedBox(constraints: BoxConstraints(maxWidth: 200))`, or use a `Row(mainAxisSize: MainAxisSize.min)` with `Flexible` children above ~360dp and a `Column` (primary first, full-width) below that.
- Ensure the es labels wrap inside their buttons rather than pushing Retry onto a second run under the secondary.
Keep the existing copy, callbacks and retrying state.

## Acceptance
- [ ] Phone 375px en and es: the primary Retry action is first and never narrower/less prominent than the outlined secondary
- [ ] Phone 375px at 2x: the actions stack with Retry on top and both stay inside the 520dp content column
- [ ] Desktop 1200px+: both actions stay on one row in en and es, copy unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
