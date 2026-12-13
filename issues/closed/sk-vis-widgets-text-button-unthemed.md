# TextButton is the only button variant left unthemed, so it renders as a Material pill

Status: claimed by codex at 2026-12-12T19:11:41Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-113002-9fbd7c15/overlay_confirmation_en_375_light.png (375px phone)
- build/screenshots/20261212-113002-9fbd7c15/overlay_catchUp_en_375_light.png (375px phone, comparison)
- build/screenshots/20261212-113002-9fbd7c15/overlay_confirmation_en_1200_light.png (1200px desktop)
Source:
- lib/core/theme/app_theme.dart (`_baseTheme`, button themes ~lines 240-292; no `textButtonTheme` entry)
- lib/core/widgets/dialog_utils.dart (`showConfirmationDialog`, TextButton at ~line 24 and ~line 35)
- lib/features/planner/presentation/widgets/catch_up_sheet.dart (ElevatedButton.icon ~line 71, OutlinedButton.icon ~line 95)
- lib/features/settings/presentation/settings_screen.dart (TextButton at ~line 647, ~line 701, TextButton.icon ~line 804)
- lib/features/practice/presentation/screens/practice_screen.dart (TextButton at ~line 758, ~line 909)

## Current
`_baseTheme` re-shapes `ElevatedButton`, `FilledButton` and `OutlinedButton` to a 8dp corner
(`AppRadius.sm`), 48dp minimum height (56dp with large touch targets) and `h24/v12` padding, but
defines no `textButtonTheme`. `TextButton` therefore keeps Flutter's Material 3 defaults:
`StadiumBorder` (a full pill), `Size(64, 40)` minimum and 12dp horizontal padding
(`_TextButtonDefaultsM3` in the Flutter SDK). It is the most-used action widget in the app
(154 references), so the mismatch shows on almost every screen: in `overlay_confirmation` the
dialog's Cancel/Confirm actions are pills inside a 16dp-radius dialog, while the same role in
`overlay_catchUp` is an 8dp-radius rectangle. Because the variant is unthemed it also ignores
`largeTouchTargets`, and at 2x text scale its label grows while its 40dp box does not, so it
misaligns against the wrapping `SectionHeader` titles that share the row.

## Proposed
Widget-level (theme): add a `textButtonTheme` next to the other three button themes in
`_baseTheme` with `shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sm))`,
`padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12)`,
`minimumSize: largeTouchTargets ? Size(_largeTargetMin, _largeTargetMin) : Size(_defaultTargetMin, _defaultTargetMin)`,
and `foregroundColor: colorScheme.primary` (destructive call sites keep using
`AppTheme.destructiveButtonStyle`). Keep TextButton as the tertiary emphasis level; this issue
only makes its geometry match the other levels.

## Acceptance
- [ ] Phone 375px: the confirmation dialog's Cancel/Confirm buttons have the same 8dp corner radius, minimum height and horizontal padding as the catch-up sheet's buttons; no pill-shaped text button remains in the overlay goldens
- [ ] Desktop 1200px+: same geometry, no stretched or oversized text buttons
- [ ] Large touch targets: TextButton grows with the same rule as Filled/Outlined/Elevated (>=48dp, 56dp in large-target mode)
- [ ] Large text (2x): a TextButton in a SectionHeader row stays vertically aligned with the wrapping title
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
