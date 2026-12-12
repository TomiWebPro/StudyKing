# Heatmap's grouped semantics hide the grid's scroll actions and can move the selected day off-screen

Status: claimed by codex-vis-fixes at 2026-12-12T01:54:41Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_es_375_light.png (375px phone, es)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (grouped Semantics node, ~lines 175-192)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (SingleChildScrollView, ~lines 208-213; select(), ~lines 135-136; cell Tooltip/GestureDetector, ~lines 257-283; selected-day summary Text, ~lines 301-305)

## Current
At 375px the heatmap strip is wider than the card body and is clipped at the card edge in every PNG (it lives in a horizontal `SingleChildScrollView`, `reverse: true`). The whole grid is then collapsed into one `Semantics` node with `excludeSemantics: true`, which also removes the scrollable's scroll-left/scroll-right actions, so a screen-reader user has no way to pan to weeks outside the viewport. `onIncrease`/`onDecrease` only call `select()`, which does `setState(() => _selectedDate = ...)` without scrolling: stepping walks the selection off-screen while announcing days that are no longer visible, and the summary line is not a live region so the change is not re-announced. The node's `onTap` simply re-selects the already-selected day.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`:
- Give the `SingleChildScrollView` a `ScrollController`.
- Keep the grouped node (to preserve the no-per-cell-flood behavior) but expose scroll actions on it (e.g. `onScrollLeft`/`onScrollRight` wired to the controller), or stop excluding the scrollable's own semantics while still excluding the 371 day cells.
- After `select()`, scroll the selected cell into view (e.g. a `GlobalKey` per day + `Scrollable.ensureVisible`, or `controller.animateTo` computed from the column index and `rowPitch`).
- Wrap the selected-day summary `Text` in `Semantics(liveRegion: true)` so the new day is announced once.
- Optionally make the node's `onTap` select the day nearest the viewport center instead of blindly re-selecting the current day.

## Acceptance
- [ ] Phone 375px: with TalkBack/VoiceOver the heatmap exposes a way to scroll the grid horizontally, and increasing/decreasing the selected day keeps the selected cell visible; the summary line is announced when it changes.
- [ ] Phone 375px: no per-cell semantics flood is reintroduced (the single grouped node remains).
- [ ] Desktop 1200px+: same behavior; existing goldens stay pixel-identical (this is behavior-only).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
