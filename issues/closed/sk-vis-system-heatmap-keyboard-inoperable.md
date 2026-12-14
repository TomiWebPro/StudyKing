# Heatmap day grid cannot be reached or operated by keyboard

Status: claimed by sk-fixer-5h at 2026-12-13T23:33:38Z
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375_light.png (375px phone, scrollable strip)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_1200_light.png (1200px desktop, full year fits)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375x2.0_dark.png (375px phone, dark, 2.0x text)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (weeks() bare GestureDetector ~lines 279-316; grid Semantics actions ~lines 333-352; page() ~lines 215-229; rtl flag ~line 318)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (Scrollbar + SingleChildScrollView, ~lines 377-393)

## Current
The only per-day interactive widget is a `GestureDetector` with `onTap` (lines 290-311); nothing in
the subtree creates a focus node (`Focus`, `InkWell`, `FocusableActionDetector`, `Shortcuts`), and
`Scrollable` in this Flutter version registers no focus or scroll intents either. The aggregate
`Semantics` node exposes `onTap`, `onIncrease`, `onDecrease`, `onScrollLeft`, `onScrollRight`
(lines 340-352), but those are assistive-technology actions, not keyboard stops. Consequences at
both widths: Tab never lands on the heatmap, arrow/Page keys cannot pan the 53-week strip at 375,
Enter/Space cannot select a day, and there is no Home/End. At 1200 the whole year fits, yet day
details remain hover/long-press only. Screen-reader users are served; keyboard-only and
switch/desktop users are not - a WCAG 2.1.1 (Keyboard) failure. At 2.0x the targets grow but the
gap is unchanged.

## Proposed
Widget-level in `daily_activity_heatmap.dart`, keeping the single-node Semantics design: wrap the
grid in one `FocusableActionDetector` (one focus stop, not per cell) with `CallbackShortcuts`:
ArrowLeft/ArrowRight select +-1 day (direction-aware via the existing `rtl` flag),
PageUp/PageDown reuse `page(+-1)`, Home/End jump to first/last day, Enter/Space `select(selected)`
(already keeps the cell in view). Paint a focus ring around the selected swatch when
`hasFocus` (reuse the 2dp selected ring or `theme.focusColor`) so focus is visible in light and
dark at 1x and 2.0x. This complements, and does not duplicate, the press/hover feedback in
`sk-vis-widgets-heatmap-cell-no-press-feedback`: that issue is about painting states on pointer
interaction, this one is about keyboard operability.

## Acceptance
- [ ] Phone 375px: Tab lands on the heatmap (`FocusManager.instance.primaryFocus` asserted), Arrow keys move the selection by one day, PageUp/Down by one viewport, Home/End jump to first/last, Enter/Space selects - all without pointer events, en and es, and mirrored correctly in RTL.
- [ ] Desktop 1200px+: same behaviour when the full year fits, plus a visible focus indicator of at least 3:1 against the grid in light and dark at 1x and 2.0x; rest-state goldens are byte-identical.
- [ ] Semantics stays one aggregate node with its existing actions; current semantics tests pass.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
