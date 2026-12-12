# Mentor AppBar title and actions hug the window edges while the chat column is capped at 840px

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (AppBar ~lines 754-813; centered body ConstrainedBox ~lines 814-818)
- lib/core/utils/responsive.dart (ResponsiveUtils.formMaxWidth = 840, ~line 34)

## Current
At 1920px the AppBar contents stretch across the whole window: the "AI Mentor" title sits at the far left and the action icons (progress report, help, read-aloud, overflow) at the far right, while everything below is centered in an 840px column. The result is that the header controls are roughly 540px away from the content they act on, and the screen reads as three disconnected zones (left title, center content, right actions).

## Proposed
Screen-level fix in `mentor_screen.dart`: constrain the AppBar content to the same grid as the body, e.g. wrap the title `Row` and the `actions` in a `Center` + `ConstrainedBox(maxWidth: ResponsiveUtils.formMaxWidth)` (actions can be wrapped in a `Row(mainAxisSize: MainAxisSize.min)` inside the same constraint), or move the header widgets into the body `Column` so AppBar only keeps the scaffold color. Keep phone/tablet behavior unchanged (the constraint is a no-op below 840px).

## Acceptance
- [ ] Phone 375px: AppBar layout unchanged (title and actions still fit, no overflow)
- [ ] Desktop 1200px+: title's left edge and the last action's right edge align with the 840px content column
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
