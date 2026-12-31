# Theming & Accessibility

## Theme System

StudyKing uses Material 3 components with a custom palette in `lib/core/theme/app_theme.dart`. Teal marks primary actions, with blue and terracotta for secondary emphasis and chart series. Light mode sets white cards on a cool, pale page and dark mode uses ink tones. Use the paired foreground and background colors in `Theme.of(context).colorScheme` so controls, text and diagrams follow the selected contrast mode.

### Look of the Standard Interface

- **Colour marks, it does not fill.** Cards and stat tiles share one surface (`AppTheme.cardDecoration`), a hairline and a soft shade; the accent sits on the icon badge and the figure stays in the text colour.
- **One family of corners.** `AppRadius`: 12 for controls, 16 for cards, 20 for floating actions, 28 for dialogs and sheets. Use the tokens, not numbers.
- **Fields read as paper.** `AppTheme.fieldFill` is white in light mode; the outline keeps 3:1 against it.
- **Type closes up as it grows.** `createTextTheme` closes up the headings; running text and labels keep Material's spacing.
- The 1999 and 2077 styles pass `standard: false` to the shared base theme and take none of this.

### Theme Modes

- **Light theme** — `AppTheme.lightTheme(fontSize, largeTouchTargets)`
- **Dark theme** — `AppTheme.darkTheme(fontSize, largeTouchTargets)`
- **High contrast light** — `AppTheme.highContrastLightTheme(fontSize, largeTouchTargets)`
- **High contrast dark** — `AppTheme.highContrastDarkTheme(fontSize, largeTouchTargets)`
- **1999 (experimental)** — `AppTheme.archive1999Theme(brightness, fontSize, largeTouchTargets)`, see [Experimental mode and the 1999 interface](experimental_1999_ui.md)

The active theme is controlled by the `themeModeEnum` setting (system/light/dark) from the settings provider.

### Theme Mode Switching

Users can toggle between light, dark, and system themes in Settings. The current mode is stored in `SettingsModel` and wired through the `settingsProvider` Riverpod provider.

## Accessibility Features

### Font Size Scaling

- Base font size is configurable (10–30 range, clamped via `UiConfig.minFontSize` / `maxFontSize`)
- Combined with system text scale factor, clamped to 1.0–2.0 range
- Applied via `MediaQuery.textScaler` override in `StudyKingApp.builder`
- One exception: Flutter caps the labels of the bottom `NavigationBar` at 1.3x,
  because five names at 2.0x do not fit a phone. A long press shows the name at
  the full size (#3422)

### Bold Text

- Can be enabled system-wide or via settings toggle
- Applied via `MediaQuery.boldTextOf(context)` combined with the `boldText` setting flag

### High Contrast Mode

- Separate high-contrast theme variants
- Can be triggered by system settings or manually enabled
- Uses `MediaQuery.highContrastOf(context)` combined with settings flag
- Takes precedence over the experimental 1999 interface

### Large Touch Targets

- Optional larger minimum tap targets for accessibility
- Applied via `MaterialApp` theme configuration

### Reduce Motion

- Disables animation transitions between tabs
- Uses `KeyedSubtree` instead of `AnimatedSwitcher` when enabled

## Theme Application

The theme is applied in `StudyKingApp.build()`:

```dart
MaterialApp(
  theme: useHighContrast
      ? AppTheme.highContrastLightTheme(fontSize: effectiveFontSize, largeTouchTargets: settings.largeTouchTargets)
      : AppTheme.lightTheme(fontSize: effectiveFontSize, largeTouchTargets: settings.largeTouchTargets),
  darkTheme: useHighContrast
      ? AppTheme.highContrastDarkTheme(fontSize: effectiveFontSize, largeTouchTargets: settings.largeTouchTargets)
      : AppTheme.darkTheme(fontSize: effectiveFontSize, largeTouchTargets: settings.largeTouchTargets),
  themeMode: settings.themeModeEnum,
);
```

## Widgets

Shared UI components are in `lib/core/widgets/`:

| Widget | Purpose |
|---|---|
| `SplashScreen` | Initial loading screen during startup |
| `ShimmerWidget` | Loading placeholder with shimmer animation |
| `ErrorRetryWidget` | Error state with retry button |
| `EmptyStateWidget` | Empty data state with illustration |
| `LoadingIndicator` | Centered loading spinner |
| `LoadingScreen` | Full-screen loading overlay |
| `MetricCard` | Stats/metric display card |
| `GradientContainer` | Container with gradient background |
| `NotFoundScreen` | 404-style route not found screen |
| `DialogUtils` | Reusable dialog helpers |
| `SnackbarUtils` | Reusable snackbar helpers |
| `ConversationInput` | Chat-style text input widget |
| `PracticePerformanceCard` | Practice performance display |
| `AnimatedBarChart` | Simple animated bar chart widget |
