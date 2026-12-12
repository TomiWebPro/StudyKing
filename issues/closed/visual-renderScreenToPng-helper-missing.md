# Missing `renderScreenToPng` helper in flutter_to_image package

Status: claimed by flutter-to-image-builder at 2026-10-18T13:20:53Z
Vision ref: docs/vision_next_term.md §1.1 (Helpers: `renderScreenToPng`, multi-locale matrix, light/dark, phone/desktop widths, text-scale sweep)

## Closeness

DRIFTING — the core `renderWidgetToPng` and golden-matrix helpers
(`renderGoldenMatrix`, `renderGoldenMatrixFull`, `renderGoldenTextScaleSweep`)
are implemented and used by every screen-level golden test. However, the vision
explicitly lists `renderScreenToPng` as a required helper, and it is absent
from `packages/flutter_to_image/lib/`. Every visual test that renders a full
screen currently hand-rolls the same `MaterialApp` + `ProviderScope` wrapping
boilerplate (`test/features/dashboard/presentation/dashboard_screen_golden_test.dart:475`,
`test/features/practice/presentation/screens/practice_screen_golden_test.dart:428`),
duplicating logic that should live in the package.

## Severity

MINOR

## Affected area

`packages/flutter_to_image/` (public API surface)

## Description

The `flutter_to_image` package exposes `renderWidgetToPng`, which wraps the
target widget in bare `Theme` / `MediaQuery` / `Directionality` / `Center`.
For full-screen widgets that expect a `MaterialApp` ancestor (locale lookups,
`ScaffoldMessenger`, `Overlay` for tooltips), callers must manually build a
`MaterialApp` tree before calling `renderWidgetToPng`. This pattern is
duplicated across every screen-level golden test:

```dart
Widget _buildScreen(Locale locale, ThemeMode theme, double textScale) {
  final themeData = theme == ThemeMode.dark ? ThemeData.dark() : ThemeData.light();
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: themeData,
    darkTheme: themeData,
    themeMode: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: const MyScreen(),
  );
}
final png = await renderWidgetToPng(_buildScreen(locale, theme, textScale), size: size);
```

## Student impact

Agents and CI rely on visual tests to catch regressions (overflow, contrast,
stale-l10n, RTL). Duplicating the `MaterialApp` scaffold in every test file
makes it easy for one test to diverge from the others (e.g. forgetting
`textScaler` or using the wrong delegates), producing goldens that do not
match production rendering. Centralising this into `renderScreenToPng` ensures
every screen golden is rendered through the same, canonical `MaterialApp`
setup, so pixel diffs reflect real regressions — not boilerplate drift.

## Steps to reproduce

1. Read `packages/flutter_to_image/lib/flutter_to_image.dart` — it exports
   `renderer.dart` and `golden_matrix.dart`.
2. Search the package for `renderScreenToPng` — it does not exist.
3. Read any screen-level golden test (e.g.
   `test/features/practice/presentation/screens/practice_screen_golden_test.dart`)
   — observe the duplicated `MaterialApp` + `ProviderScope` boilerplate.

## Expected per vision vs Actual in code

- **Expected:** `renderScreenToPng(Widget screen, {required Size size,
  required Locale locale, required ThemeMode themeMode, required
  localizationsDelegates, required supportedLocales, double textScale,
  double pixelRatio, ...}) → Future<Uint8List>` — wraps `screen` in a
  `MaterialApp` with the given locale/theme/textScale/delegates and delegates
  to `renderWidgetToPng`.
- **Actual:** No such helper exists. Each golden test hand-rolls the
  `MaterialApp` wrapper (`packages/flutter_to_image/lib/src/renderer.dart:58`
  defines `renderWidgetToPng` only; there is no `renderScreenTo*` symbol).

## Code analysis

- `packages/flutter_to_image/lib/flutter_to_image.dart:1` — barrel file
  exports `src/renderer.dart` and `src/golden_matrix.dart`.
- `packages/flutter_to_image/lib/src/renderer.dart:58` — defines
  `renderWidgetToPng` and `renderWidgetToImageResult` but no screen-level
  helpers.
- `packages/flutter_to_image/test/renderer_test.dart` — tests
  `renderWidgetToPng` / `renderWidgetToImageResult` but no screen variant.
- `test/features/practice/presentation/screens/practice_screen_golden_test.dart:428`
  — `_buildPracticeScreen` manually wraps in `MaterialApp`.
- `test/features/dashboard/presentation/dashboard_screen_golden_test.dart:475`
  — `_buildDashboardApp` manually wraps in `MaterialApp`.

## Solidification criteria

1. `packages/flutter_to_image` exports `renderScreenToPng` and
   `renderScreenToImageResult`.
2. `renderScreenToPng` wraps the supplied `screen` widget in a `MaterialApp`
   with the given `locale`, `themeMode`, `textScale`,
   `localizationsDelegates`, and `supportedLocales`, then delegates to
   `renderWidgetToImageResult`.
3. The package's own test suite includes unit + widget tests for both helpers
   (sizes, locales, themes, textScale, pixelRatio, textDirection).
4. `docs/development/visual-testing.md` documents the new API and the
   boilerplate it replaces.
5. `flutter analyze` in the package root is clean.
6. `flutter test` in the package root passes.
