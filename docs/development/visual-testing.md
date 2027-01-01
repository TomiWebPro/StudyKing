# Visual Testing Guide

## Overview

StudyKing uses **golden (visual) tests** to catch regressions in pixel-level
UI quality that structural widget assertions cannot detect: layout overflow,
contrast, density, hierarchy, stale-l10n strings, desktop-width truncation,
and RTL chevron placement.

The mechanism is the `flutter_to_image` package (`packages/flutter_to_image/`),
which renders any Flutter widget to a PNG (`Uint8List`) headlessly under
`flutter test` — no emulator or GPU required. Agents and CI use these PNG
diffs to *see* the UI and optimise it.

> **Vision reference:** `docs/vision_next_term.md` §1.1

---

## When to add a golden test

| Situation | Add a golden? |
|---|---|
| New top-level screen (dashboard, planner, teaching, mentor, practice, lessons) | ✅ Yes — one golden test per screen |
| Pure widget with locale/theme/width/RTL sensitivity (e.g. `DashboardNavCard`) | ✅ Yes |
| Pure logic or model (no UI) | ❌ No — use unit tests |
| Widget already has structural widget tests (`findsOneWidget`) | ✅ Add golden to verify pixels |

Every top-level screen must have **at least one golden test** consumed from
`packages/flutter_to_image/`. See issue template `visual-*.md` for the
accepted criteria.

---

## Current golden test coverage

| Screen / Widget | Golden test file | Matrix |
|---|---|---|
| `DashboardNavCard` | `test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart` | en/es × 390/1024/1440 × light/dark + text-scale sweep + RTL |
| `SummaryRow` | `test/features/dashboard/presentation/widgets/summary_row_golden_test.dart` | en/es × 390/1024/1440 × light/dark + text-scale sweep |
| `DashboardScreen` | `test/features/dashboard/presentation/dashboard_screen_golden_test.dart` | en/es × 390/844/1024/1440/1920 × light/dark |
| `PlannerScreen` | `test/features/planner/presentation/planner_screen_golden_test.dart` | en/es × 390/844/1024/1440/1920 × light/dark + text-scale sweep |
| `MentorScreen` | `test/features/mentor/presentation/mentor_screen_golden_test.dart` | en/es × 390/844/1024/1440/1920 × light/dark + text-scale sweep |
| `LessonListScreen` | `test/features/lessons/presentation/lesson_list_screen_golden_test.dart` | en/es × 390/844/1024/1440/1920 × light/dark + text-scale sweep |
| `PracticeScreen` | `test/features/practice/presentation/screens/practice_screen_golden_test.dart` | en/es × 390/844/1024/1440/1920 × light/dark + text-scale sweep |
| `TutorScreen` | `test/features/teaching/presentation/tutor_screen_golden_test.dart` | en/es × 390/844/1024/1440/1920 × light/dark + text-scale sweep |
| 24 top-level screens (registry) | `test/features/screen_golden_matrix_test.dart` | en/es × 390/1024/1440 × light/dark × 1.0/1.5/2.0 text scale + 320×640 at 1.0x (+ RTL for direction-sensitive screens) |
| 42 shared widgets (registry) | `test/core/widgets/shared_widgets_golden_test.dart` | en/es × 390/1024/1440 × light/dark + 390px 2.0x text-scale sweep |
| 1999 interface, all screens | `test/features/r99_screens_test.dart` | en/es × 390/1024/1440 × light/dark + phone 1.5x/2.0x sweep (`test/goldens/screens/themes/r99/`) |
| 2077 interface, all screens | `test/features/n77_screens_test.dart` | en/es × 390/1024/1440 × light/dark + phone 1.5x/2.0x sweep (`test/goldens/screens/themes/n77/`) |
| Chinese & German, all interfaces | `test/features/languages_screens_test.dart` | zh/de × standard/1999/2077 × every screen × 390/1024/1440 (`test/goldens/screens/languages/`) |
| Visual settings | `test/features/visual_settings_golden_test.dart` | high contrast, bold text, large touch targets, reduced motion, font size 24 × main tabs/settings/profile × en/es × 390/1024/1440 (`test/goldens/screens/settings/`) |

All screen and widget baselines are captured at high pixel density: phone
viewports (390×844, 844×390 landscape) at 3x (1170×2532, 2532×1170) and
tablet (1024×1366) / desktop (1440×900) at 2x (2048×2732, 2880×1800).

The registry matrix covers every top-level screen that previously had no
golden: `onboarding_dialog`, `practice_results_screen`, `topic_list_screen`, `subject_list_screen`,
`flashcard_review_screen`, `question_bank_screen`, `session_tracker_screen`,
`session_history_screen`, `subject_selection_screen`, `subject_detail_screen`,
`subject_stats_tab`, `llm_task_manager_screen`, `content_library_screen`, `quick_guide_screen`,
`practice_session_screen`, `profile_screen`, `topic_detail_screen`,
`exam_session_screen`, `source_detail_screen`, `upload_screen`,
`lesson_detail_screen`, `api_config_screen`, `focus_timer_screen` and
`task_models_screen`.

### Local responsive screenshots

`test/features/responsive_golden_test.dart` covers all 28 feature screens,
the populated planner calendar and subject statistics. Tab roots include the
app shell. Each view runs the Android and iOS tap target, label and contrast
checks and compares the whole viewport with its local PNG when available.

| Viewport | Locale | Theme | Text scale | Pixel ratio | PNG size |
|---|---|---|---|---|---|
| 390×844 phone | English | Light | 1× | 3× | 1170×2532 |
| 844×390 landscape | English | Light | 1× | 3× | 2532×1170 |
| 1024×1366 tablet | English | Light | 1× | 2× | 2048×2732 |
| 1024×1366 tablet | Spanish | Dark | 1.5× | 2× | 2048×2732 |
| 1440×900 desktop | English | Light | 1× | 2× | 2880×1800 |
| 1440×900 desktop | Spanish | Dark | 1.5× | 2× | 2880×1800 |

The Spanish API provider field and its open menu also run at 2× on the phone.
`test/features/onboarding_flow_golden_test.dart` opens the modal over the
dashboard and advances through all six pages. It checks the expanded API key
explanation, reachable actions and return to the shell. The 320×640 Spanish
case uses 2× text. The registry separately covers the first page.

When adding a feature screen, use the file stem as the builder key in
`responsiveScreens` or the shared registry. The coverage guard checks every
`lib/features/**/*_screen.dart` file. Generate the baselines on Linux with
Flutter 3.50.3, inspect the changes and keep the PNGs local.

```bash
flutter test --update-goldens test/features/responsive_golden_test.dart test/features/onboarding_flow_golden_test.dart test/features/popup_golden_test.dart
```

### Secondary pages, popups and populated flows

`test/features/popup_golden_test.dart` compares the entire viewport, including
the screen behind the popup. Each interaction starts from a fresh page. The
test waits for a foreground route or menu and checks the expected widget for
named popups. Time, services, study materials, scheduled lessons and backup
data come from test fixtures. No credentials, real calls or student data are
needed. The PNG filenames in `test/goldens/screens/flows/popups/` identify the
screen and action.

| Area | States covered |
|---|---|
| Startup and return | Due-review and weak-topic pickers, splash, loading, missing route, restart, startup failure, local reset, data notice, plan extension, interrupted lesson |
| Subjects and study materials | New subject with and without seeded topics, topic editing and dependencies, session details, source filters and actions, uploaded text, interrupted upload, audio capability notice, lesson exit, flashcard answer |
| Practice and exams | Mode and subject pickers, weak areas, sources with and without questions, spaced review, prerequisites, question editor, empty pools, unassigned topics, all question input types, drawn graph, missed questions, history, interrupted and expired drafts |
| Planner and focus | Roadmap actions, study plan feasibility, catch-up, availability, hour and date pickers, booking, rescheduling, cancellation, running and interrupted timers, study limits |
| Tutor and mentor | Conversation, roadmap and lesson proposals, report, call consent, active call, microphone denial, image picker, drawing canvas and lesson completion |
| Settings and profile | Preferences, account deletion, model configuration and errors, language, avatar, analytics, backup warnings, password, section selection, overwrite, identity mismatch and restore result |
| History and question bank | Filters, menus, creation, editing, batch deletion, malformed CSV details, import and export prompts |

The phone is the default (390×844 logical, 3× capture). Fifteen flows additionally run in dark mode on a 844×390 landscape phone, a 1024×1366 tablet and a 1440×900 desktop.
Loading indicators and the running
timer use fixed frame times. The stock Material date picker has seven
45.7 dp day columns on phones. Calendar dialogs check the 44 dp minimum,
labels and contrast. The remaining captures also check the Android 48 dp
minimum. A few small text runs use 3× rasterization for the contrast check
after measuring the controls at their actual logical size.

The coverage guard scans core screen filenames and widget classes ending in
`Dialog`, `Sheet` or `Notice`. Register the expected class in `popupWidgets`,
add the flow and review the PNG. The onboarding suite owns `OnboardingDialog`.
Shared N77 and R99 containers are excluded. Inline dialogs, menus and
conditional branches need explicit cases. The guard does not enumerate every
disabled action, service failure, or combination of popup, locale and size.
Native file pickers, camera previews and operating system permission prompts
are outside Flutter's widget renderer. The tests cover the in-app prompts
around those operations with simulated files and permission results.

### Registry-driven matrix

Instead of one hand-written golden file per screen, every screen is one
`ScreenGoldenEntry` in `test/features/screen_golden_matrix_test.dart`:
a name, a builder `(locale, theme, textScale) => Widget` that returns the
fully wrapped screen (`ProviderScope` overrides + fakes, per AGENTS.md), and
an optional `directionSensitive` flag.

`runScreenGoldenRegistry` (in `test/helpers/screen_golden_registry.dart`)
renders each entry across the full matrix and **asserts the variants differ**:
a render that is byte-identical across text scales, locales, widths or themes
fails the test instead of passing vacuously. It also re-renders one cell and
asserts byte-identical output (determinism) and, for direction-sensitive
screens, asserts RTL differs from LTR.

All current registry entries fail on layout overflow, including at 2× text.

Every entry is also rendered at the narrow 320×640 phone width, at 1.0x only
(en/es × light/dark), and the matrix covers phone 390×844, tablet 1024×1366
and desktop 1440×900. 320dp is the narrowest supported phone width (`xs` is
< 600dp); the text-scale sweep stays at the three modern sizes because 320dp
at 1.5x/2.0x overflows broadly and would only grow the tolerance list. Each narrow render verifies its pixel dimensions, and 1.0x narrow overflows
fail even for entries that tolerate large-text overflows.

### Shared-widget registry

`lib/core/widgets/` is covered the same way: every fixture is one
`WidgetGoldenEntry` in `test/helpers/widget_golden_registry.dart` (name,
the source file(s) it renders, fixture height, builder). The suite passes
`assertTextScaleDiffers: true`, so the 2.0x cell must differ from 1.0x
even when no local PNG baseline exists; pure-shape fixtures without text
opt out with a documented reason. `test/core/widgets/widget_golden_registry_test.dart`
is the completeness gate: it fails when a file under `lib/core/widgets/` has
no fixture (or documented exemption) and when a registry entry points at a
file that no longer exists.

---

## API reference

### `renderWidgetToPng`

```dart
Future<Uint8List> renderWidgetToPng(
  Widget widget, {
  Size size = const Size(1080, 1920),
  double pixelRatio = 2.0,
  Locale? locale,
  ThemeMode themeMode = ThemeMode.system,
  double textScale = 1.0,
  List<LocalizationsDelegate<dynamic>>? localizationsDelegates,
  List<Locale>? supportedLocales,
  Brightness? brightness,
  TextDirection textDirection = TextDirection.ltr,
})
```

Renders `widget` to PNG bytes. The widget is wrapped internally with
`MediaQuery` (size, text-scale), `Theme` (light/dark), `Directionality`
(LTR), and an optional `Localizations` delegate wrapper. `textDirection`
controls the `Directionality` wrapper — pass `TextDirection.rtl` to force
RTL rendering for an LTR locale (useful for catching layout-mirroring
regressions on widgets like `DashboardNavCard`).

### `renderWidgetToImageResult`

Like `renderWidgetToPng` but returns an `ImageResult` carrying metadata
(`size`, `pixelRatio`, `locale`).

### `renderScreenToPng`

Like `renderWidgetToPng` but wraps the supplied `screen` widget in a
`MaterialApp` with the given locale, theme, text-scale, localisation
delegates, and `textDirection` before rendering. Use this for
**screen-level** golden tests where the widget expects a `MaterialApp`
ancestor (for `Theme`, `Overlay`, `ScaffoldMessenger`, or `Localizations`).

```dart
Future<Uint8List> renderScreenToPng(
  Widget screen, {
  required Size size,
  double pixelRatio = 2.0,
  required Locale locale,
  required ThemeMode themeMode,
  double textScale = 1.0,
  required List<LocalizationsDelegate<dynamic>> localizationsDelegates,
  required List<Locale> supportedLocales,
  Brightness? brightness,
  TextDirection textDirection = TextDirection.ltr,
})
```

Example — rendering a full screen golden:

```dart
final png = await renderScreenToPng(
  ProviderScope(
    overrides: [
      sessionRepositoryProvider.overrideWithValue(fakeSessionRepo),
    ],
    child: const MyScreen(),
  ),
  size: const Size(375, 800),
  locale: const Locale('es'),
  themeMode: ThemeMode.dark,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
);
expectLater(png, matchesGoldenFile('test/goldens/screens/my_screen_es_390_dark.png'));
```

If the screen does not include its own `Scaffold`, wrap it:

```dart
await renderScreenToPng(
  Scaffold(body: MyScreen()),
  ...
);
```

The optional `brightness` parameter resolves `ThemeMode.system` to light or dark,
mirroring `renderWidgetToPng`. It is ignored when `themeMode` is explicitly
`ThemeMode.light` or `ThemeMode.dark`.

`textDirection` is applied as a `Directionality` wrapper inside the
MaterialApp's `builder`, overriding the locale-based directionality resolution
for screen content (default `TextDirection.ltr`). This lets golden tests force
RTL rendering to catch layout-mirroring regressions without needing an RTL
locale.

### `renderScreenToImageResult`

Like `renderScreenToPng` but returns an `ImageResult` carrying metadata
(`size`, `pixelRatio`, `locale`).

### Golden matrix helpers

```dart
String buildGoldenPath(
  String name, Locale locale, Size size, ThemeMode theme, {
  TextDirection? textDirection,
})
```

Returns a path following the convention:
`test/goldens/screens/<name>_<locale>_<width>_<theme>.png`

When `textDirection` is `TextDirection.rtl`, a `_rtl` suffix is appended before
the `.png` extension (e.g. `test/goldens/screens/<name>_en_390_light_rtl.png`), giving
RTL goldens a distinct path from their LTR counterparts. When `null` or
`TextDirection.ltr` (the default), no suffix is appended — LTR is the default
direction and needs no token, preserving backward compatibility.

```dart
Future<Map<String, Uint8List>> renderGoldenMatrix(
  Widget widget, {
  required List<Locale> locales,
  required List<Size> sizes,
  ThemeMode themeMode = ThemeMode.system,
  ...
  required GoldenPathBuilder pathBuilder,
})
```

Renders across every locale × size combination and returns a map of
golden-path → PNG bytes.

### `renderScreenGoldenMatrix`

Screen-level, single-theme counterpart of `renderGoldenMatrix` (widget-level).
Use this for a **screen-level** golden matrix across `locales × sizes` in a
single theme — e.g. `en`/`es` × phone/desktop in `ThemeMode.light` — without
the extra `themes` dimension that `renderScreenGoldenMatrixFull` carries:

```dart
Future<Map<String, Uint8List>> renderScreenGoldenMatrix(
  Widget Function(Locale locale, ThemeMode theme) screenBuilder, {
  required List<Locale> locales,
  required List<Size> sizes,
  required ThemeMode themeMode,
  Brightness? brightness,
  double pixelRatio = 2.0,
  double textScale = 1.0,
  TextDirection textDirection = TextDirection.ltr,
  required List<LocalizationsDelegate<dynamic>> localizationsDelegates,
  required List<Locale> supportedLocales,
  required GoldenPathBuilder pathBuilder,
})
```

Like `renderScreenGoldenMatrixFull`, `screenBuilder` is invoked **once per
cell**, producing a fresh `MaterialApp` (and `Overlay`) per cell, so screens
whose `AppBar` uses `Tooltip`/`PopupMenuButton` render without the
"entry already present in a different Overlay" error. Pass your `ProviderScope`
+ `Scaffold` wrapping inside `screenBuilder`:

```dart
final goldens = await renderScreenGoldenMatrix(
  (locale, theme) => ProviderScope(
    overrides: [studentIdValueProvider.overrideWithValue('test-student')],
    child: const MyScreen(),
  ),
  locales: [const Locale('en'), const Locale('es')],
  sizes: [const Size(375, 800), const Size(1200, 800)],
  themeMode: ThemeMode.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  pathBuilder: (locale, size, theme) =>
      buildGoldenPath('my_screen', locale, size, theme),
);
for (final entry in goldens.entries) {
  expectLater(entry.value, matchesGoldenFile(entry.key));
}
// → 4 goldens: my_screen_en_375_light.png … my_screen_es_1200_light.png
```

### `renderScreenGoldenMatrixFull`

Screen-level counterpart of `renderGoldenMatrixFull`. Use this for
**screen-level** golden matrices (a `MaterialApp`-rooted screen across
`en`/`es` × phone/desktop × light/dark).

```dart
Future<Map<String, Uint8List>> renderScreenGoldenMatrixFull(
  Widget Function(Locale locale, ThemeMode theme) screenBuilder, {
  required List<Locale> locales,
  required List<Size> sizes,
  required List<ThemeMode> themeModes,
  Brightness? brightness,
  double pixelRatio = 2.0,
  double textScale = 1.0,
  required List<LocalizationsDelegate<dynamic>> localizationsDelegates,
  required List<Locale> supportedLocales,
  required GoldenPathBuilder pathBuilder,
})
```

[`renderGoldenMatrixFull`] renders a *single* widget instance across all cells,
which breaks for `MaterialApp`-rooted screens whose `AppBar` uses
`Tooltip`/`PopupMenuButton` — their `OverlayEntry` is reused across cells and
Flutter throws "entry already present in a different Overlay".
`renderScreenGoldenMatrixFull` solves this by taking a `screenBuilder` that is
invoked **once per cell**, producing a fresh `MaterialApp` (and therefore a
fresh `Overlay`) each time. Pass your `ProviderScope` + `Scaffold` wrapping
inside `screenBuilder`:

```dart
final goldens = await renderScreenGoldenMatrixFull(
  (locale, theme) => ProviderScope(
    overrides: [studentIdValueProvider.overrideWithValue('test-student')],
    child: const MyScreen(),
  ),
  locales: [const Locale('en'), const Locale('es')],
  sizes: [const Size(375, 800), const Size(1200, 800)],
  themeModes: [ThemeMode.light, ThemeMode.dark],
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  pathBuilder: (locale, size, theme) =>
      buildGoldenPath('my_screen', locale, size, theme),
);
for (final entry in goldens.entries) {
  expectLater(entry.value, matchesGoldenFile(entry.key));
}
```

This replaces the manual `MaterialApp` + `renderWidgetToPng` loop documented
below for screens that need an `Overlay`.

### `renderScreenGoldenTextScaleSweep`

Screen-level counterpart of `renderGoldenTextScaleSweep`. Use this to render a
`MaterialApp`-rooted screen across a sweep of text scales (e.g. `1.0x`, `1.5x`,
`2.0x`) for accessibility/regression coverage. Like `renderScreenGoldenMatrixFull`,
it takes a `screenBuilder` invoked **once per cell** so `Overlay` entries never
collide:

```dart
final sweeps = await renderScreenGoldenTextScaleSweep(
  (locale, theme) => ProviderScope(
    overrides: [studentIdValueProvider.overrideWithValue('test-student')],
    child: const MyScreen(),
  ),
  locale: const Locale('en'),
  size: const Size(1200, 800),
  textScales: [1.0, 1.5, 2.0],
  themeMode: ThemeMode.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  pathBuilder: (locale, size, textScale, theme) =>
      buildGoldenPathWithTextScale('my_screen', locale, size, textScale, theme),
);
for (final entry in sweeps.entries) {
  expectLater(entry.value, matchesGoldenFile(entry.key));
}
```

This replaces the manual per-scale `MaterialApp` + `renderWidgetToPng` loop that
every screen golden test currently hand-rolls (see
`test/features/mentor/presentation/mentor_screen_golden_test.dart:157` and
`test/features/planner/presentation/planner_screen_golden_test.dart:187`).

### `saveGoldenPathBytes`

After any matrix helper returns `Map<String, Uint8List>` (path → PNG bytes),
call this function once to persist every entry to disk — no manual loop needed:

```dart
Map<String, String> saveGoldenPathBytes(
  Map<String, Uint8List> pathToPngs, {
  required String outputDir,
})
```

- Creates parent directories recursively (delegates to [`savePng`](#savepng--imagecomparisonresultsavediff)).
- On error for one entry, logs a message via `print` and **continues** with the
  rest — one bad cell does not abort the entire matrix.
- Returns `Map<String, String>` mapping original paths to saved file paths.
- Empty input returns an empty map immediately.

Example usage after a matrix render:

```dart
final goldens = await renderScreenGoldenMatrixFull(
  (locale, theme) => ProviderScope(
    overrides: [/* fakes */],
    child: const MyScreen(),
  ),
  locales: [const Locale('en'), const Locale('es')],
  sizes: [const Size(375, 800), const Size(1200, 800)],
  themeModes: [ThemeMode.light, ThemeMode.dark],
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  pathBuilder: (locale, size, theme) =>
      buildGoldenPath('dashboard', locale, size, theme),
);
// Persist all N files in one call.
final saved = saveGoldenPathBytes(goldens, outputDir: 'test/goldens');
print('Wrote ${saved.length} golden files.');
```

Safe to call from inside or outside `runAsync` — the underlying writes are
synchronous `dart:io`, unaffected by the `flutter_test` `FakeAsync` clock.
The package's own tests (`packages/flutter_to_image/test/save_golden_path_bytes_test.dart`)
verify: empty input → empty output; non-empty input writes every entry byte-exact;
one failing entry does not abort others; returned paths start with `outputDir`;
and integration through both `renderGoldenMatrix` and `renderScreenGoldenMatrixFull`.

---

## Image diff helper

### `compareImages`

When a golden test fails, `matchesGoldenFile` reports the numeric pixel
count but does **not** produce a visual diff. The `compareImages` helper
fills that gap so agents and CI can attach a diff PNG to an issue — exactly
as called for in `docs/vision_next_term.md` §1.1 ("visual diffs are
attached to issues: expected vs actual PNG + diff"):

```dart
Future<ImageComparisonResult> compareImages(
  Uint8List expected,
  Uint8List actual, {
  Color highlightColor = Colors.red,
  double tolerance = 0.0,
})
```

- **`expected`**, **`actual`** — PNG-encoded byte arrays (e.g. from
  `renderWidgetToPng` or `renderScreenToPng`). Both must have the same
  dimensions.
- **`highlightColor`** — colour used to paint differing pixels in the
  diff image (default `Colors.red`).
- **`tolerance`** — acceptable *fraction* of differing pixels (0.0–1.0).
  When `differingPixels / totalPixels ≤ tolerance`, `matches` is `true`.
  Use a small value (e.g. `0.05`) to tolerate anti-aliasing jitter between
  golden regeneration runs.

Returns an `ImageComparisonResult`:

| Field | Type | Description |
|---|---|---|
| `matches` | `bool` | `true` if the diff is within `tolerance` |
| `differingPixels` | `int` | exact count of differing pixels |
| `totalPixels` | `int` | total pixels compared |
| `percentDifferent` | `double` | 0.0–100.0 percentage |
| `diffPng` | `Uint8List` | PNG where matching pixels are copied from `expected` and differing pixels are highlighted |
| `width` | `int` | width of the compared images |
| `height` | `int` | height of the compared images |

### Usage — producing a diff PNG for an issue

```dart
final expected = await renderScreenToPng(
  const MyScreen(),
  size: const Size(375, 800),
  locale: const Locale('en'),
  themeMode: ThemeMode.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
);
// ... after a UI change ...
final actual = await renderScreenToPng(/* same args */);

final result = await compareImages(expected, actual);
if (!result.matches) {
  // Persist the expected, actual, and diff PNGs so they can be attached to
  // an issue for visual review (vision_next_term.md §1.1 agent loop).
  await savePng(expected, 'build/visual-issues/visual-foo_expected.png');
  await savePng(actual, 'build/visual-issues/visual-foo_actual.png');
  await result.saveDiff('build/visual-issues/visual-foo_diff.png');
  print('${result.differingPixels}/${result.totalPixels} pixels differ '
        '(${result.percentDifferent}%)');
}
```

Must be called from within a `testWidgets` callback (same as
`renderWidgetToPng`) because PNG decoding and PNG encoding perform real
engine async work that the test binding's FakeAsync clock cannot drive.
`savePng` / `ImageComparisonResult.saveDiff` may be called outside
`runAsync`: their underlying write is synchronous (`dart:io` `File` APIs), so
it is unaffected by the FakeAsync clock — unlike `compareImages`, they do not
need a `testWidgets` binding and are safe to call from dev tooling.

The package's own test suite (`packages/flutter_to_image/test/diff_test.dart`)
verifies: identical images match, different images differ, diff PNG is a
valid PNG with correct dimensions, tolerance boundary behaviour, custom
highlight colour, dimension-mismatch throws `StateError`, and `percentDifferent`
is correct for 0 % and 100 % diffs. (`packages/flutter_to_image/test/file_io_test.dart`)
verifies `savePng` writes byte-exact files, creates nested parent dirs, and
that `ImageComparisonResult.saveDiff` persists the diff PNG.

### `savePng` / `ImageComparisonResult.saveDiff`

```dart
String savePng(Uint8List pngBytes, String path)
Future<String> ImageComparisonResult.saveDiff(String path)
```

`savePng` writes any PNG byte array — a rendered screen, an `expected` image,
or an `actual` image — to `path` on disk, creating parent directories
recursively, and returns the path. `ImageComparisonResult.saveDiff` is a
convenience that persists the diff PNG returned by `compareImages` (delegating
to `savePng`). Use them to review the expected image, actual image and diff locally.

```dart
final expected = await renderScreenToPng(...);
final actual = await renderScreenToPng(...);
final result = await compareImages(expected, actual);
if (!result.matches) {
  await savePng(expected, 'build/visual-issues/visual-foo_expected.png');
  await savePng(actual, 'build/visual-issues/visual-foo_actual.png');
  await result.saveDiff('build/visual-issues/visual-foo_diff.png');
}
```

Both helpers perform a synchronous `dart:io` write, so they are unaffected by
the `flutter_test` `FakeAsync` clock and need no `runAsync` — they can be
called from any `test`/`testWidgets` context or from dev tooling. They use
`dart:io` and are therefore for `flutter test` (VM) / dev contexts only, not
release app code or the web. A write failure (e.g. `path` is an existing
directory) throws `StateError`.

---

## Accessibility: WCAG contrast ratio

### `calculateContrastRatio(foreground, background)`

Returns the WCAG 2.1 contrast ratio between two colours — a value from `1`
(same colour) to `21` (pure white on pure black). Per WCAG AA, normal text
requires ≥ 4.5 and large text ≥ 3.0.

```dart
import 'package:flutter/material.dart';
import 'package:flutter_to_image/flutter_to_image.dart';

final ratio = calculateContrastRatio(
  const Color(0xFF333333), // foreground
  const Color(0xFFFFFFFF), // background
);
print(ratio); // ~14.79 — passes both AA and AAA
```

Constants are exported for convenience:
- `kContrastRatioNormalText` — `4.5` (normal text, < 18.6 px)
- `kContrastRatioLargeText` — `3.0` (large text, ≥ 18.6 px bold or ≥ 24 px regular)

### `isAccessibleAA`, `isAccessibleAAA`

Convenience predicates wrapping the ratio calculation:

```dart
// Normal text (most UI text):
if (!isAccessibleAA(Color(0xFFAAAAAA), Color(0xFFF5F5F5))) {
  print('Foreground/background pair fails WCAG AA — lower contrast needed');
}

// Large headers:
if (isAccessibleAAA(headerColor, bgColor)) {
  print('Header meets AAA — excellent legibility');
}
```

Both helpers treat colours as opaque (the alpha channel is ignored) so callers
can pass any `Color` without worrying about opacity.

### Using contrast checks in golden-matrix tests

Add contrast assertions alongside your pixel-level golden assertions to catch
low-contrast regressions automatically:

```dart
testWidgets('DashboardNavCard passes AA contrast in dark theme', (tester) async {
  // Render the widget in dark theme.
  final png = await renderWidgetToPng(
    DashboardNavCard(...),
    size: const Size(375, 800),
    themeMode: ThemeMode.dark,
  );
  expect(png, isNotEmpty);

  // Assert that the card's main text colour against its background meets WCAG AA.
  // Use known colours from the widget's ThemeData rather than parsing pixels.
  final bg = ThemeData.dark().cardColor;
  final fg = DefaultTextStyle.of(tester.element(find.byType(DashboardNavCard))).style?.color ?? Colors.white;
  expect(isAccessibleAA(fg!, bg), isTrue,
    reason: 'Text must meet WCAG AA ≥ 4.5:1 in dark theme',
  );
});
```

The package's own test suite (`packages/flutter_to_image/test/contrast_test.dart`)
verifies: same-colour yields ratio 1.0, black-on-white yields 21.0, order is
symmetric, known WCAG test pairs match spec values within tolerance, `isAccessibleAA`
correctly classifies borderline grey-pairs, and constants equal their expected values.

## Golden file path convention

```
test/goldens/widgets/<widget>_<locale>_<width>_<theme>.png
test/goldens/widgets/<widget>_<locale>_<width>_<theme>_rtl.png
test/goldens/screens/<screen>_<locale>_<width>_<theme>.png
test/goldens/screens/<screen>_<locale>_<width>_<theme>_rtl.png
```

`test/goldens/widgets/` holds isolated widget/component fixtures.
`test/goldens/screens/` holds whole user-facing screens, runs, states and
flows. Screens keep their suite subfolders under `screens/`.

| Field | Values | Example |
|---|---|---|
| `<locale>` | `en`, `es` | `en` |
| `<width>` | phone `390`, tablet `1024`, desktop `1440` | `390` |
| `<theme>` | `light`, `dark` | `light` |
| `<direction>` _(optional)_ | `_rtl` for `TextDirection.rtl` | `_rtl` |

The optional `_rtl` suffix is appended when a golden is rendered with
`TextDirection.rtl` so that RTL and LTR variants for the same name × locale ×
width × theme do not collide. LTR renders omit the suffix (backward compatible).

**Example:** `test/goldens/screens/lesson_list_es_390_dark.png` (LTR)
**Example:** `test/goldens/screens/lesson_list_es_390_dark_rtl.png` (RTL)

Use `goldenPath()` / `goldenPathWithTextScale()` from
`test/helpers/visual_goldens.dart` (backed by `buildGoldenPath()` and
`buildGoldenPathWithTextScale()` from the package) with an explicit
`GoldenKind.widget` or `GoldenKind.screen` — they enforce the convention for
you and thread the `textDirection` parameter into the `_rtl` suffix
automatically.

---

## Golden file lifecycle

### Are golden PNGs tracked in git?

Keep all golden images local. Git ignores every PNG under `test/goldens/`
(`widgets/`, `screens/` and their subfolders). The screen workflow never
uploads images or differences.

### Generating goldens

To (re)generate golden files locally:

```bash
flutter test --update-goldens
```

Or target a specific test file:

```bash
flutter test test/features/lessons/presentation/lesson_list_screen_golden_test.dart --update-goldens
flutter test test/features/mentor/presentation/mentor_screen_golden_test.dart --update-goldens
```

### Pruning orphaned goldens

Renamed or removed golden tests leave their old PNGs behind, where they rot
unverified. Check for orphans with:

```bash
./scripts/check_orphan_goldens.sh
```

It re-renders every golden variant in export mode, walks the whole
`test/goldens/` tree (`widgets/` and `screens/`), and lists (never deletes)
PNGs that no test produces. Pass another checkout's directory to audit it
without touching it: `./scripts/check_orphan_goldens.sh /path/to/test/goldens`.

### Running golden tests

```bash
flutter test test/features/lessons/presentation/lesson_list_screen_golden_test.dart
flutter test test/features/mentor/presentation/mentor_screen_golden_test.dart
```

Run with `--update-goldens` to create missing files. Once generated, a
pixel difference fails the local comparison.

### CI behaviour

On a clean checkout, `expectLocalViewport` reports each missing local PNG
and skips only the pixel comparison. The same test still checks the
interaction, layout, contrast, control labels and target sizes.

For the other matrices, `expectVisualGolden` reports missing baselines (#656).

- **In CI** (`CI=true`, set by GitHub Actions) `expectVisualGolden` calls
  `markTestSkipped` with the missing path and the
  `flutter test --update-goldens` reason, so the skip is visible in the test
  summary instead of a green pass.
- **Locally** it prints a one-line notice and returns.
- Every skipped comparison increments `missingGoldenBaselineSkips`, asserted
  in `test/helpers/visual_goldens_test.dart`, so a refactor cannot
  reintroduce the silent early return.

The registry matrix therefore also has a deterministic render/compare gate
(`.github/workflows/screen-goldens.yml` + `scripts/check_screen_goldens.sh`):
the matrix is rendered twice and both runs must be byte-identical.
The runner discards the temporary images. The variant-distinctness
and determinism assertions inside the test run in the normal `flutter test`
job as well, so the suite can fail in CI even without committed baselines.

### Golden SHA-256 manifest

PNG baselines stay untracked, but their identity is committed as one file:
`test/goldens/SHA256SUMS`. It records the SHA-256 of every baseline PNG under
`test/goldens/` as `<64-hex>  <relative path>` (sorted by POSIX path). Only
this hash file is uploaded/committed when goldens are updated.

```bash
# After regenerating local golden PNGs:
python3 scripts/golden_hashes.py write   # update test/goldens/SHA256SUMS
python3 scripts/golden_hashes.py check   # verify local PNGs match it
```

The `golden-hashes` job in `.github/workflows/screen-goldens.yml` regenerates
the same baseline PNGs with `flutter test --update-goldens` on the CI runner
and runs `python3 scripts/golden_hashes.py check`. CI fails if any committed
hash is missing, changed, or if the run produces unexpected PNGs. The manifest
covers baseline fixtures produced by the golden suites; export-only gallery
images from `scripts/generate_screenshots.ps1` (`widgets/r99/` controls and
1999/2077 notice captures) are not part of it.

---

## Test patterns (per AGENTS.md)

### No Hive I/O

Golden tests must **not** touch Hive. Inject `fixedStudentId` and hand-written
fakes instead of `StudentIdService` or real repositories:

```dart
ProviderScope(
  overrides: [
    lessonRepositoryProvider.overrideWithValue(fakeRepo),
    sessionRepositoryProvider.overrideWithValue(fakeSessionRepo),
    studentIdValueProvider.overrideWithValue('test-student'),
  ],
  child: LessonListScreen(args: LessonListArgs(...)),
)
```

### Hand-written fakes

Use hand-written fake classes (not `mockito`/`mocktail`):

```dart
class _FakeLessonRepository extends LessonRepository {
  final List<Lesson> _lessons;
  _FakeLessonRepository({List<Lesson>? lessons}) : _lessons = lessons ?? [];

  @override
  Future<Result<List<Lesson>>> getAll() async => Result.success(_lessons);
  // ...
}
```

### Wrappers for screens that need an Overlay

The `flutter_to_image` package wraps widgets in `Theme`, `MediaQuery`,
`Directionality`, `SizedBox`, `RepaintBoundary`, and `View` — but **not**
`MaterialApp`/`Navigator`/`Overlay`. Screens whose `AppBar` contains a
`Tooltip` or `IconButton` need an `Overlay` ancestor, which `MaterialApp`
provides internally.

**Preferred — use `renderScreenGoldenMatrix` (single theme) or
`renderScreenGoldenMatrixFull` (light/dark):** each builds a fresh
`MaterialApp` *per matrix cell*, so `OverlayEntry` is never reused and you
avoid the "entry already present in a different Overlay" error. Pass a
`screenBuilder` that returns the fully-wrapped screen (ProviderScope +
Scaffold + screen):

```dart
final goldens = await renderScreenGoldenMatrixFull(
  (locale, theme) => MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: theme == ThemeMode.dark ? ThemeData.dark() : ThemeData.light(),
    themeMode: theme,
    home: ProviderScope(
      overrides: [/* fakes */],
      child: const MyScreen(),
    ),
  ),
  locales: [const Locale('en'), const Locale('es')],
  sizes: [const Size(375, 800), const Size(1200, 800)],
  themeModes: [ThemeMode.light, ThemeMode.dark],
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  pathBuilder: (locale, size, theme) =>
      buildGoldenPath('my_screen', locale, size, theme),
);
```

**Fallback — loop manually (one `MaterialApp` per matrix cell):** only when
you need full control over `textScale`/`pixelRatio` per cell that the helper
doesn't expose, or when rendering a single screen (not a matrix):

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
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: ProviderScope(
      overrides: [/* fakes */],
      child: const MentorScreen(),
    ),
  );
}
```

Each matrix cell builds a fresh `MaterialApp`, avoiding
`OverlayEntry` reuse errors ("entry already present in a different Overlay")
when `renderWidgetToPng` is called multiple times.

### Unit vs widget tests

- **Unit tests** (pure logic): package tests for `buildGoldenPath`, etc.
- **Widget tests** (UI rendering): golden tests that render widgets via
  `renderWidgetToPng` and assert with `matchesGoldenFile`.

Keep them in **separate files**.

---

## Golden matrix

For each golden-tested screen, render across the following matrix:

| Dimension | Values |
|---|---|
| **Locale** | `en`, `es` |
| **Width** | `390` (phone), `1024` (tablet), `1440` (desktop) |
| **Theme** | `light`, `dark` |

**Example matrix (8 files):**

```
test/goldens/screens/lesson_list_en_390_light.png
test/goldens/screens/lesson_list_en_390_dark.png
test/goldens/screens/lesson_list_en_1440_light.png
test/goldens/screens/lesson_list_en_1440_dark.png
test/goldens/screens/lesson_list_es_390_light.png
test/goldens/screens/lesson_list_es_390_dark.png
test/goldens/screens/lesson_list_es_1440_light.png
test/goldens/screens/lesson_list_es_1440_dark.png
```

Use `renderGoldenMatrix` to render all combinations in one call, or loop
manually for full control over `textScale` and `pixelRatio`. For
**screen-level** matrices, use `renderScreenGoldenMatrix` (single theme) or
`renderScreenGoldenMatrixFull` (light/dark) — both build a fresh `MaterialApp`
per cell; see [Wrappers for screens that need an
Overlay](#wrappers-for-screens-that-need-an-overlay).

### `buildGoldenPathWithTextScale`

```dart
String buildGoldenPathWithTextScale(
  String name,
  Locale locale,
  Size size,
  double textScale,
  ThemeMode theme, {
  TextDirection? textDirection,
  String directory = 'test/goldens',
})
```

Returns a path following the convention:
`<directory>/<name>_<locale>_<width>x<textScale>_<theme>.png`

`directory` overrides the golden root (default `test/goldens`), letting app
suites separate `test/goldens/widgets/` from `test/goldens/screens/`.

When `textDirection` is `TextDirection.rtl`, a `_rtl` suffix is appended before
the `.png` extension (e.g. `test/goldens/screens/<name>_en_390x1.0_light_rtl.png`),
giving RTL goldens a distinct path from their LTR counterparts. When `null` or
`TextDirection.ltr` (the default), no suffix is appended (backward compatible).

Used by `renderGoldenTextScaleSweep` (widget-level) and
`renderScreenGoldenTextScaleSweep` (screen-level) to produce unique, sortable
filenames for each text scale (e.g. `mentor_screen_en_1440x1.5_light.png`).

---

## Accessibility checks

Golden tests should also verify accessibility:

### Contrast
Ensure text/background pairs meet WCAG 2.1 AA contrast (≥ 4.5:1). Review
golden images on both light and dark themes.

### Touch targets (≥ 48dp)
Any tappable element must be at least 48 × 48 logical pixels. Check in the
golden image or add a `testWidgets` assertion:

```dart
expect(
  tester.renderObject<RenderBox>(find.byKey(tapTargetKey)).size,
  greaterThanOrEqualTo(const Size(48, 48)),
);
```

### Semantics labels
Verify that interactive widgets have `Semantics` labels:

```dart
expect(find.bySemanticsLabel('Start AI Tutoring'), findsOneWidget);
```

### Automated registry pass

`runScreenGoldenRegistry` runs the four guidelines above
(`androidTapTargetGuideline`, `iOSTapTargetGuideline`,
`labeledTapTargetGuideline`, `textContrastGuideline`) for every registry
entry at phone width, English, light theme, at 1.0x and 2.0x text scale - the
same guideline set `visualMatrix` uses through the shared
`expectAccessible` helper. A failing guideline fails the entry's test.

A pre-existing defect that is tracked elsewhere can be excluded for one
entry with `accessibilityOptOutReason`; the reason is printed and must link
its issue:

```dart
ScreenGoldenEntry(
  name: 'lesson_detail_screen',
  accessibilityOptOutReason:
      'AI Tutor bottom-bar tap target is 32dp high: '
      'https://github.com/TomiWebPro/StudyKing/issues/3436',
  build: ...,
),
```

Remove the opt-out once the linked issue is fixed. The harness itself is
covered by `test/features/screen_golden_registry_a11y_test.dart` (a 20dp
`IconButton` must fail the pass, an opted-out entry must be skipped loudly,
and every opt-out must carry a reason and an issue link).

---

## Localisation verification

When rendering with `locale: const Locale('es')`, verify the golden image
shows Spanish strings (not English). This catches stale-l10n bugs where a
screen caches `l10n` in a local variable instead of reading it in `build()`.

The `flutter_to_image` package passes the `locale` to a `Localizations`
wrapper. Combine with `AppLocalizations.localizationsDelegates` and
`AppLocalizations.supportedLocales` from `lib/l10n/generated/app_localizations.dart`.

### Package-level locale-fidelity guarantee

The package itself guarantees that the `locale` parameter actually changes
pixels: `packages/flutter_to_image/test/locale_fidelity_test.dart` renders the
*same* locale-aware widget under `Locale('en')` and `Locale('es')` (via a
hand-written `LocalizationsDelegate` fake) and asserts the resulting PNGs
**differ** — across `renderWidgetToPng`, `renderScreenToPng`, and
`renderScreenGoldenMatrixFull`. This catches regressions that would otherwise
silently collapse every `es` golden to its `en` twin (the exact stale-l10n
class this matrix exists to detect). New localisation-sensitive helpers
should extend this guarantee rather than rely solely on `matchesGoldenFile`
path distinctness.

---

## RTL / text-direction testing

The `flutter_to_image` package supports explicit text-direction control on
both widget-level and screen-level APIs via the `textDirection` parameter:

### Widget-level — `renderWidgetToPng` / `renderWidgetToImageResult`

The `textDirection` parameter wraps the widget in a `Directionality` widget
(default `TextDirection.ltr`):

```dart
final rtl = await renderWidgetToPng(
  const MyWidget(),
  size: const Size(375, 800),
  textDirection: TextDirection.rtl,
);
```

`ImageResult.textDirection` reflects the requested direction.

### Screen-level — `renderScreenToPng` / `renderScreenToImageResult`

When rendering a `MaterialApp`-rooted screen, `textDirection` is applied as a
`Directionality` wrapper inside the MaterialApp's `builder`, **overriding** the
locale-based directionality resolution. This lets you force RTL rendering for
an LTR locale (e.g. `en`) to test layout mirroring without needing an RTL
locale:

```dart
final result = await renderScreenToImageResult(
  const MyScreen(),
  size: const Size(375, 800),
  locale: const Locale('en'),
  themeMode: ThemeMode.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  textDirection: TextDirection.rtl,
);
expect(result.textDirection, TextDirection.rtl);
```

### Screen-level matrix helpers

`renderScreenGoldenMatrix`, `renderScreenGoldenMatrixFull`, and
`renderScreenGoldenTextScaleSweep` all accept and forward `textDirection`:

```dart
final rtlGoldens = await renderScreenGoldenMatrixFull(
  (locale, theme) => MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData.light(),
    home: ProviderScope(
      overrides: [/* fakes */],
      child: const MyScreen(),
    ),
  ),
  locales: [const Locale('en')],
  sizes: [const Size(375, 800)],
  themeModes: [ThemeMode.light],
  textDirection: TextDirection.rtl,
  pathBuilder: (locale, size, theme) =>
      buildGoldenPath('my_screen_rtl', locale, size, theme),
);
```

For a direction-sensitive screen (e.g. one with a leading icon and trailing
actions), the RTL and LTR renders should produce **different pixels**:

```dart
final ltr = await renderScreenToPng(/* textDirection: TextDirection.ltr */);
final rtl = await renderScreenToPng(/* textDirection: TextDirection.rtl */);
expect(rtl, isNot(equals(ltr)));
```

---

## Export screenshots for review

From PowerShell at the StudyKing project root, run:

```powershell
./scripts/generate_screenshots.ps1
```

The command runs the existing screenshot fixtures, loads Roboto and Material
Icons from the Flutter SDK, and prints the PNG count and the path to a fresh
folder under `build/screenshots/`. These exports leave `test/goldens/` available
for the usual baseline comparisons.

Full-screen exports include phone (390×844 @3x = 1170×2532), landscape
(844×390 @3x), tablet (1024×1366 @2x = 2048×2732), and desktop
(1440×900 @2x = 2880×1800), plus wide desktop (1920×1080). Filenames include
the logical width, so `tutor_screen_es_1440_dark.png` identifies the desktop
export. Widget and text-scale sweeps use their existing fixture sizes.

Every supported language now has golden coverage:

- English and Spanish run through the full screen matrix, responsive suite,
  1999/2077 theme suites and visual-settings suite.
- Chinese and German run through `test/features/languages_screens_test.dart`
  for every registered screen/tab in all three interface styles
  (standard/1999/2077) at phone, tablet and desktop, with bundled
  `NotoSerifHans` fallback glyphs loaded for Chinese so the PNGs are readable.

### Golden folder map

| Folder | Contents |
|---|---|
| `test/goldens/widgets/` | Isolated widget/component fixtures (shared widgets, dashboard widgets, practice mode grid, lesson navigation, 1999 control gallery) |
| `test/goldens/widgets/r99/` | 1999 interface button/control states exported by `r99_controls_test.dart` |
| `test/goldens/screens/` | Full user-facing screen captures: screen registry matrix, per-screen suites, visual states and overlays (`en`/`es`, light/dark, text scales, RTL) |
| `test/goldens/screens/themes/r99/` | 1999 interface across all screens, `en`/`es`, light/dark, phone/tablet/desktop, plus 1.5x/2.0x phone sweep |
| `test/goldens/screens/themes/n77/` | 2077 interface across all screens, same matrix |
| `test/goldens/screens/languages/` | Chinese and German across all screens × standard/1999/2077 × phone/tablet/desktop |
| `test/goldens/screens/settings/` | High contrast, bold text, large touch targets, reduced motion and font size 24 × main tabs/settings/profile × en/es × phone/tablet/desktop |
| `test/goldens/screens/flows/` | Responsive screen viewports (`responsive/`), onboarding flows (`onboarding/`) and popup flows (`popups/`) |

The 1999/2077 suites and the language suites pump the real `StudyKingShell`
tabs, rooms and Flutter widget trees at logical size with the shared 3x/2x
capture ratio, so screenshots show the actual painted UI rather than 1x
thumbnails.

For a one-off gallery export (all screenshot suites copied to a fresh folder
under `build/screenshots/`), run `./scripts/generate_screenshots.ps1`; it also
includes the screen matrix, language, 1999/2077 and 1999-controls suites.
The controls of the 1999 interface in every state are written by
`test/core/theme/r99_controls_test.dart`.

When adding a screenshot suite under `test/features/`, name it
`*_golden_test.dart`, register `setUpAll(loadScreenshotFonts)`, and submit PNGs
through `expectVisualGolden` from `test/helpers/visual_goldens.dart`.

---

## Regenerating after intentional UI changes

1. Run with `--update-goldens`:
   ```bash
   flutter test --update-goldens \
     test/features/screen_golden_matrix_test.dart \
     test/features/responsive_golden_test.dart \
     test/features/onboarding_flow_golden_test.dart \
     test/features/popup_golden_test.dart \
     test/features/languages_screens_test.dart \
     test/features/r99_screens_test.dart \
     test/features/n77_screens_test.dart \
     test/features/visual_settings_golden_test.dart \
     test/features/visual_states_golden_test.dart
   ```
   Add every `*_golden_test.dart` file for the per-screen and widget suites.
2. Review the new golden PNGs visually (open them in an image viewer or run
   `./scripts/generate_screenshots.ps1` for a flat gallery). Check modern
   phone, tablet and desktop files; the PNG pixel dimensions should be
   1170×2532 (phone), 2048×2732 (tablet) and 2880×1800 (desktop).
3. Update the committed hash manifest and keep the PNGs local:
   ```bash
   python3 scripts/golden_hashes.py write
   git add test/goldens/SHA256SUMS
   ```
   Commit the test, app, documentation and `SHA256SUMS` changes only.
