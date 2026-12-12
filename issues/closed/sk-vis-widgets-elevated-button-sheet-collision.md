# ElevatedButton has no themed container and disappears on bottom sheets

Status: claimed by codex-study at 2026-12-12T10:38:19Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-103322-cb831ec2/overlay_catchUp_en_375_light.png (375px phone)
- build/screenshots/20261212-103322-cb831ec2/overlay_catchUp_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-103322-cb831ec2/overlay_catchUp_en_375x2.0_light.png (375px phone, 2.0x text)
Source:
- lib/core/theme/app_theme.dart (elevatedButtonTheme sets elevation/padding/shape but no backgroundColor/foregroundColor, ~lines 164-181; bottomSheetTheme sets only shape, ~line 215)
- lib/features/planner/presentation/widgets/daily_plans_section.dart (CatchUpSheet: ElevatedButton.icon ~line 114, ElevatedButton.icon ~line 126, OutlinedButton.icon ~line 138)

## Current

In the catch-up sheet the two primary actions are `ElevatedButton.icon`s, but their container is invisible: M3 gives `ElevatedButton` the `surfaceContainerLow` background and `BottomSheet` the same `surfaceContainerLow` default, and the app theme overrides neither, so both resolve to the identical colour.

Measured from the current PNGs (pixel sampling inside the button labels' rows):

- Light: sheet background and button interior are both `#F8F1FA` (248,241,250) - contrast 1:1.
- Dark: both are `#1D1B20` (29,27,32) - contrast 1:1.
- The third action, an `OutlinedButton`, draws a visible 1dp `#7A757F` (light) / `#948E99` (dark) outline.

So in one action stack the *tertiary* action is the only one that looks like a button, while the two primary actions read as bare icon+text. In the 2.0x golden the same rows still have no fill, and the second action is additionally cut at the sheet edge (already covered by `sk-vis-widgets-catch-up-sheet-triplicated`).

The same unthemed `ElevatedButton` is the root cause of the already-open `sk-vis-plan-roadmaps-create-button-invisible`, where it renders `#F8F1FA` on the page surface at 1.05:1. That issue proposes a widget-level fix in `roadmaps_tab.dart`; this one is the theme-level manifestation, which would otherwise survive that fix.

## Proposed

Theme-level, in `app_theme.dart`:

1. Give `ElevatedButton` an explicit container so it is never the same colour as its parent surface: `backgroundColor: colorScheme.secondaryContainer`, `foregroundColor: colorScheme.onSecondaryContainer` (or retire `ElevatedButton` for primary actions and use `FilledButton`, which already gets `primary`/`onPrimary`). Apply the same in the high-contrast and dark scheme builders.
2. Set `bottomSheetTheme.backgroundColor` explicitly (e.g. `colorScheme.surfaceContainerLow`) next to the shape, so a future button/sheet colour change cannot silently collide again.

Keep the sheet's copy, order and three-action flow unchanged.

## Acceptance

- [ ] Phone 375px: every `ElevatedButton` in the catch-up sheet has ≥3:1 contrast against the sheet background in light and dark (WCAG 1.4.11 non-text contrast)
- [ ] The two primary sheet actions read as more prominent than the outlined tertiary action in light and dark
- [ ] Desktop 1200px+: same container colours, no regression in the existing roadmaps tab
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
