# Catch-up overlay golden renders a hand-rolled sheet, not the production launcher

Status: claimed by codex-dec13 at 2026-12-13T00:24:00Z
Shard: system
Screenshots:
- build/screenshots/20261213-003210-47aeb3b4/overlay_catchUp_en_375_light.png (375px phone)
- build/screenshots/20261213-003210-47aeb3b4/overlay_catchUp_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261213-003210-47aeb3b4/overlay_catchUp_en_1200_light.png (1200px desktop)
Source:
- test/features/visual_states_golden_test.dart (_ShowOverlayState.initState, catchUp branch ~lines 70-74)
- lib/features/planner/presentation/widgets/catch_up_sheet.dart (showCatchUpSheet, ~lines 8-35; CatchUpSheet.build ~lines 47-116)

## Current
The golden builds `CatchUpSheet(daysAway: 3, onStrategy: (_) {})` inside a plain
`showModalBottomSheet(context: context, builder: ...)`, while production opens
the same sheet with `isScrollControlled: true` and `useSafeArea: true` and
computes `daysAway` from `plannerProvider` (absence deviation or missed days).
Two visible consequences in this run's PNGs:
- At 2.0x text the golden sheet is capped at the default 9/16 height. The
  "Extend plan by 3 days" button is cut by the bottom edge of the viewport
  (OCR reads "Extend plan by 3"; the primary-filled button reaches the last
  pixel row at x≈16..358) and the "Regenerate Plan" action is entirely below
  the fold. Production's `isScrollControlled` sheet can grow to full height.
- The golden can never regress the launcher itself (day-count copy, safe-area
  inset, sheet height policy) - the exact concerns of the closed
  `sk-vis-system-catch-up-sheet-unbounded-desktop` and
  `sk-vis-widgets-catch-up-sheet-triplicated` issues.
At 1.0x and 1200px the PNG looks correct, which is why this stayed hidden: the
stand-in only diverges from production at large text scale.

## Proposed
Test-level fix (no production UI change): drive the golden through the real
launcher, `showCatchUpSheet(context, ref)`, inside a `ProviderScope` whose
`plannerProvider` is overridden with an empty/absent plan state (so `daysAway`
is deterministic), and keep the existing `visualApp` surface. If the provider
override is too heavy, at minimum mirror every launcher argument
(`isScrollControlled: true`, `useSafeArea: true`, `daysAway` from the same
helper the launcher uses) so the golden renders the production configuration.
Add a 2.0x assertion that all three strategy actions are reachable (visible or
scrollable), not just the first two.

## Acceptance
- [ ] Phone 375px: at 1.0x and 2.0x, the catch-up sheet shows all three actions (scrollable is acceptable) and the sheet height matches the production `isScrollControlled` presentation
- [ ] Desktop 1200px+: sheet content stays capped at 640dp and centered
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
