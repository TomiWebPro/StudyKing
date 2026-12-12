# Chips are shrink-wrapped to ~20dp tap targets (below the 48dp minimum), even with Large Touch Targets on

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop)

Source:
- lib/core/theme/app_theme.dart (chipTheme in `_baseTheme`, ~lines 70-75; repeated in `highContrastLightTheme` ~274-279 and `highContrastDarkTheme` ~424-429)
- lib/features/dashboard/presentation/widgets/syllabus_switcher.dart (ChoiceChip via `_buildChip`, ~line 60)
- lib/features/dashboard/presentation/widgets/badges_card.dart (Chip, ~line 58)
- lib/features/practice/presentation/screens/exam_session_screen.dart (ChoiceChip grids, ~lines 619, 738)

## Current
The theme configures every chip as:

```dart
chipTheme: ChipThemeData(
  shape: AppRadius.roundedSm,
  labelStyle: createTextTheme(fontSize).labelSmall, // 10px * 1.3
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
),
```

`labelSmall` is 10px (13px line height), plus 2dp vertical padding, with `shrinkWrap`
adding no extra hit area, so an interactive chip (syllabus switcher, badges,
exam duration/question-count ChoiceChips) is roughly 20-24dp tall - about half
of the 48dp Material minimum. The same three lines are duplicated in both
high-contrast themes, and `chipTheme` never consults `largeTouchTargets`, so a
user who enables the app's "Large Touch Targets" setting still gets tiny chip
targets (only Elevated/Filled/Outlined buttons grow, and IconButtons are always
48). This is a separate control class from
`sk-vis-system-icon-button-touch-targets`.

## Proposed
Theme-level (widget-level fallback for one-off chips):
- Change `materialTapTargetSize` to `MaterialTapTargetSize.padded` (keeps the
  compact visual size while expanding the hit area to 48dp), or wrap chip
  labels in a `ConstrainedBox(constraints: BoxConstraints(minHeight: 48))`.
- Make `chipTheme` respect `largeTouchTargets` (pass it into the ChipThemeData so
  enabling the setting also bumps chip height/padding).
- De-duplicate the three identical `ChipThemeData` blocks into one helper so the
  setting applies consistently in normal and high-contrast themes.
- Ensure the visual density doesn't regress: chips in the dashboard syllabus
  switcher should still read as a compact row at 375px.

## Acceptance
- [ ] Phone 375px: every interactive chip (dashboard syllabus switcher, badges, exam ChoiceChips) has a >=48x48dp hit area (assert with `tester.getSize(...)` or a `SemanticsTester` tap-target check) without changing its visual height beyond the padded hit area
- [ ] Desktop 1200px+: chip rows still lay out without overflow or wrapping regression in en and es
- [ ] `largeTouchTargets: true` increases chip hit area as well (covered by a widget test on `AppTheme.lightTheme(largeTouchTargets: true)`)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
