# Checklist highlight border shifts the first item's content out of alignment

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (EmptyDashboardChecklist item `Container`, ~lines 176-196)

## Current
The first incomplete "Get started" checklist item is wrapped in a bordered `Container` with `padding: EdgeInsets.all(8)`, while every other item uses `padding: EdgeInsets.all(4)` and no border (`empty_dashboard_checklist.dart:186-195`). The 1px border participates in layout, so the highlighted row's content is shifted 5 logical px right (and 4 logical px down) relative to its siblings: 1px border + 4px extra padding.

Measured on the 375px light golden at 2x DPR: the highlighted item's 48x48 icon box starts at x=98 image px (49 logical), while the three sibling icon boxes start at x=88 image px (44 logical). The highlight border rectangle spans x=97..652 image px, so the icon sits flush against the border instead of being inset like the siblings are inset from their row edges. The icon column reads ragged, and the highlighted row is not vertically centered within its own border.

## Proposed
Paint the highlight without affecting layout: use one `padding: EdgeInsets.all(4)` for every item and move the border to `foregroundDecoration` (or a non-layout-affecting `DecoratedBox`/`Stack` overlay) so all rows share the same content box. If extra breathing room for the highlighted item is desired, add it symmetrically to every item. Widget-level change in `empty_dashboard_checklist.dart` only.

## Acceptance
- [ ] Phone 375px: the checklist icon boxes share one left edge (all at 44 logical px on the 375 golden); the highlighted row's content is vertically centered inside its border.
- [ ] Desktop 1200px+: same alignment holds (the 5 logical px shift is gone at every width).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (dashboard goldens regenerated).
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
