# Switch, checkbox, slider, segmented and tab controls fall back to Material defaults

Status: claimed by codex-study at 2026-12-12T10:38:21Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-060336-954c8f30/planner_screen_en_375_light.png (375px phone; Study plan / Calendar / Roadmaps TabBar)
- build/screenshots/20261212-060336-954c8f30/app_shell_settings_en_375_light.png (375px phone; settings SwitchListTile rows, OCR SegmentedButton lower in the page)
- build/screenshots/20261212-060336-954c8f30/practice_screen_en_375_light.png (375px phone; practice mode cards as a third "pick one" pattern)
Source:
- lib/core/theme/app_theme.dart (_baseTheme: appBar/listTile/iconButton/chip/progress/card/buttons/bottomSheet/navBar/navRail/FAB/divider/snackBar/dialog/textSelection/inputDecoration themes, ~lines 103-300; no switchTheme, checkboxTheme, sliderTheme, segmentedButtonTheme or tabBarTheme)
- lib/features/planner/presentation/planner_screen.dart (TabBar, ~line 356)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (SegmentedButton<bool>, ~line 345)
- lib/features/settings/presentation/settings_screen.dart (SwitchListTile ~lines 210-225, SegmentedButton<OcrMode> ~line 249, Slider ~line 616)
- lib/features/practice/presentation/screens/practice_session_screen.dart (Checkbox, ~line 1218)

## Current
Every interactive component in the app is themed through `_baseTheme` with the `AppRadius` scale (4/8/12/16/24) and the seeded color scheme - except the selection controls. On the 375px goldens the planner's view switcher is a stock TabBar (thin underline indicator, no container) while the settings screen and the study-plan form use a stock SegmentedButton (stadium outline plus a checkmark that appears only when selected and shifts the label), and practice presents the same "choose one" role as full-width cards. Switches, sliders and checkboxes render at raw Material defaults as well. The result is four different selected-state languages for one interaction, and the SegmentedButton's stadium radius reads as a different design system from the 8dp-rounded buttons, inputs and cards around it.

## Proposed
Theme the missing controls in `_baseTheme` instead of styling them per call site:
- `segmentedButtonTheme`: `shape: AppRadius.roundedSm` (8dp), `showSelectedIcon: false` (no width shift on selection), selected background `secondaryContainer`, selected foreground `onSecondaryContainer`, side `outlineVariant`.
- `tabBarTheme`: pill indicator (`BoxDecoration(color: secondaryContainer, borderRadius: AppRadius.circularSm)`), `indicatorSize: TabBarIndicatorSize.tab`, `dividerColor: Colors.transparent`, `labelColor: onSurface`, `unselectedLabelColor: onSurfaceVariant`, `labelStyle` from `titleSmall`.
- `switchTheme` / `checkboxTheme`: thumb/fill from `primary` / `onPrimary`, unchecked track/outline from `outlineVariant`, `materialTapTargetSize: padded`.
- `sliderTheme`: `trackHeight: 4`, `thumbRadius: 8`, `activeTrackColor: primary`, `inactiveTrackColor: surfaceContainerHighest`, `overlayRadius: 16`, `showValueIndicator` only where the value is already labelled.
Then keep one visual language for the switchers: either move the planner tabs to the themed SegmentedButton (three simple page switches, `TabBarView` can stay) or keep the TabBar but with the pill indicator above. Widget-level scope; the theme entries cover settings, planner, practice and mentor without touching their logic. Keep the practice mode cards as cards - they carry icons and descriptions - but align their radius and selected tint with the same tokens.

## Acceptance
- [ ] Phone 375px: planner tabs, settings OCR mode selector and study-plan subject toggle share one 8dp corner radius, one selected fill and one label style; switches, sliders and checkboxes use `primary`/`outlineVariant` instead of Material defaults.
- [ ] Desktop 1200px+: the same components keep the same shape and color, planner tabs still switch pages, and no label clips in `en` or `es`.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
