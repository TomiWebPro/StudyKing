# App bar drops every primary action at 1.5x text even when the title has room

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-051858-b5e77bc1/dashboard_screen_es_375x1.5_light.png (375px phone, es, 1.5x text)
Source:
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar._actions, ~lines 59-68; _largeMobile ~lines 37-39)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (DashboardHeader, commands ~lines 26-47)

## Current

At 375px with 1.5x text the Spanish dashboard app bar shows only the overflow ⋮: both primary actions (Export, Settings) and Quick Guide are gone from the bar. The title "Panel de Estudio" renders on one line and ends with roughly 79dp of free space before the ⋮, so there is no collision to justify hiding them.

Cause: `_largeMobile` is true whenever the screen is mobile and `scale(16) > 20` (i.e. text scale > 1.25), and `_actions` then sets `visible = []` whenever `commands.length > 1`, moving every command into the overflow menu regardless of the actual title width. At 1x the same header shows Export + Settings as icon buttons plus ⋮ (2 primary actions, `take(2)`, plus overflow for Quick Guide). The earlier issues covered the opposite trade-off (keeping two actions while the title ellipsized) and the 1x cap policy, but not this branch, which removes the actions entirely.

## Proposed

Make the large-text collapse width-aware instead of scale-triggered, at widget level in `screen_app_bar.dart` (affects every top-level screen):

- Keep at least one primary action while it fits; degrade one action at a time (2 → 1 → 0) rather than jumping from 2 to 0.
- Measure the title (TextPainter with the effective `titleLarge` style and the clamped text scaler) against the available width (`constraints.maxWidth - inset * 2 - action widths - leading width`) and only move an action into the overflow when the title would actually be clipped.
- At 1.5x the toolbar height already grows via `heightFor`, so spend that vertical space (2-line title) before dropping affordances.

## Acceptance

- [ ] Phone 375px, 1.5x text (es dashboard): Export and Settings remain as icon buttons beside ⋮, or at minimum one primary action remains; title shows no ellipsis.
- [ ] Desktop 1200px+: unchanged — all commands render inline.
- [ ] 2.0x text: title never ellipsizes mid-word; actions degrade one at a time into the menu.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
