# Navigation bar labels use one color for selected and unselected destinations

Status: open
Shard: system
Screenshots:
- build/screenshots/20261214-043928-b20673a5/app_shell_en_375_light.png (375px phone, light)
- build/screenshots/20261214-043928-b20673a5/app_shell_es_1200_dark.png (1200px desktop, es, dark)
Source:
- lib/core/theme/app_theme.dart (NavigationBarThemeData.labelTextStyle ~line 336)
- lib/main.dart (StudyKingShell NavigationBar ~line 921)

## Current
`navigationBarTheme.labelTextStyle` is set to `WidgetStatePropertyAll(createTextTheme(fontSize).labelSmall)`. `createTextTheme` only sets size, height and weight - it never sets a color - so the resolved style is identical for selected and unselected destinations and the label color falls back to the inherited `onSurface` in both states. Material 3's default deliberately distinguishes them (`onSurface` selected, `onSurfaceVariant` unselected), so today only the indicator pill and icon color communicate which destination is active; the label text no longer does.

## Proposed
Widget-level theme change in `app_theme.dart`:
```dart
labelTextStyle: WidgetStateProperty.resolveWith((states) {
  final base = createTextTheme(fontSize).labelSmall;
  return base.copyWith(
    color: states.contains(WidgetState.selected)
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant,
  );
}),
```

## Acceptance
- [ ] Phone 375px: selected destination label renders in `onSurface`, unselected labels in `onSurfaceVariant`, in both light and dark
- [ ] Desktop 1200px+: same, and the text-contrast guideline still passes
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
