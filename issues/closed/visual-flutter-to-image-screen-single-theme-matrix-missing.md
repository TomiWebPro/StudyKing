# flutter_to_image has no screen-level single-theme matrix helper (`renderScreenGoldenMatrix`)

Status: claimed by flutt-to-image at 2026-10-20T13:29:08Z
## Vision ref

`docs/vision_next_term.md` §1.1 — "Helpers: `renderWidgetToPng`,
`renderScreenToPng`, multi-locale matrix (`en`/`es`), light/dark,
phone/desktop widths, text-scale sweep." The widget-level matrix surface is
mirrored at the screen level (`renderScreenGoldenMatrixFull`,
`renderScreenGoldenTextScaleSweep`), but the **single-theme screen matrix**
helper is missing — the screen-level counterpart of the widget-level
`renderGoldenMatrix`.

§1.2 acceptance: "Package ... unit-tested itself (sizes, locales, themes)."
§1.2 acceptance #4: "Finder issues must cite `file:line` of the untested
widget and propose the exact golden matrix to add."

## Closeness assessment

DRIFTING. The package matrix API is asymmetric:

| Level | single-theme | multi-theme | text-scale sweep |
|---|---|---|---|
| widget | `renderGoldenMatrix` ✅ | `renderGoldenMatrixFull` ✅ | `renderGoldenTextScaleSweep` ✅ |
| screen | **MISSING** ❌ | `renderScreenGoldenMatrixFull` ✅ | `renderScreenGoldenTextScaleSweep` ✅ |

Every widget-level matrix helper has a screen-level counterpart **except**
`renderGoldenMatrix`: there is no `renderScreenGoldenMatrix`. This forces
single-theme screen matrix tests to either misuse `renderScreenGoldenMatrixFull`
with a one-element `themeModes` list (semantically misleading) or hand-roll the
per-cell loop with `renderWidgetToPng` + a manual `MaterialApp` — the exact
boilerplate the closed issue `visual-flutter-to-image-screen-matrix-helper-missing.md`
was meant to eliminate for the screen surface.

Compounding this, the `renderScreenToPng` API reference in
`docs/development/visual-testing.md` (lines 84-96) is stale: it omits the
`textDirection` parameter that the code (`renderer.dart:298`) and the package
`README.md` both document, so a builder following the docs cannot discover
screen-level RTL support.

## Severity

Low-Medium — no broken user journeys today (workarounds exist), but the package's
matrix API is incomplete and the docs mislead about screen-level `textDirection`.
This stalls the §1 "continuously develop packages/flutter_to_image" goal: a
newcomer reaching for a single-theme screen matrix has no purpose-built helper,
increasing the chance they reach for the reused-widget `renderGoldenMatrixFull`
and hit the "Overlay entry already present in a different Overlay" crash on
screens whose `AppBar` has a `Tooltip`/`PopupMenuButton` (the very trap the
existing screen helpers were designed to avoid).

## Affected area

- `packages/flutter_to_image/lib/src/golden_matrix.dart` — defines
  `renderGoldenMatrix` (single-theme widget, line 25) and
  `renderScreenGoldenMatrixFull` (multi-theme screen, line 235) but **no**
  single-theme screen matrix helper.
- `packages/flutter_to_image/lib/flutter_to_image.dart` — barrel doc-comment
  (lines 4-12) lists `renderGoldenMatrix`, `renderGoldenMatrixFull`,
  `renderGoldenTextScaleSweep`, `renderScreenGoldenMatrixFull`,
  `renderScreenGoldenTextScaleSweep` — no single-theme screen helper to name.
- `packages/flutter_to_image/test/golden_matrix_test.dart` — tests
  `renderGoldenMatrixFull`, `renderScreenGoldenMatrixFull`,
  `renderScreenGoldenTextScaleSweep` and their `textDirection` variants, but has
  no `renderScreenGoldenMatrix` group to lock in the single-theme screen behaviour.
- `docs/development/visual-testing.md` §"Screen-level matrix helpers"
  (lines 158-208) documents `renderScreenGoldenMatrixFull` and
  `renderScreenGoldenTextScaleSweep` but not a single-theme screen helper; §"API
  reference → renderScreenToPng" (lines 84-96) omits `textDirection`.

## Description

`renderGoldenMatrix` iterates `locales × sizes` calling `renderWidgetToPng` with
a single `themeMode`. Its screen-level equivalent would iterate the same
`locales × sizes` calling `renderScreenToPng` (which builds a fresh `MaterialApp`
per cell via `screenBuilder`, avoiding `Overlay` reuse). Such a helper does not
exist; only `renderScreenGoldenMatrixFull` (which loops `locales × sizes ×
themeModes`) exists.

The asymmetry is visible in every dimension except this one: the package has a
single-theme widget matrix, a multi-theme widget matrix, a text-scale widget
sweep, a multi-theme screen matrix, and a text-scale screen sweep — yet no
single-theme screen matrix. The natural, consistent place for a builder writing a
single-theme (light-only) screen golden — "render `MentorScreen` across
`en`/`es` × `375`/`1200` in `ThemeMode.light`" — is absent.

## Steps to reproduce (real student journey)

1. A builder wants a golden matrix for a screen across locales × widths in a
   single theme (e.g. `TutorScreen` en/es × 375/1200 light).
2. They look at `packages/flutter_to_image/lib/src/golden_matrix.dart` and find
   `renderScreenGoldenMatrixFull` (takes `List<ThemeMode>`) but no single-theme
   screen matrix helper, while the widget-level `renderGoldenMatrix` (takes a
   single `ThemeMode`) exists.
3. They either pass `themeModes: [ThemeMode.light]` to the multi-theme helper
   (misleading) or hand-roll the loop (regressing the boilerplate the helper was
   meant to remove).

## Expected per vision vs Actual in code

- Expected: a `renderScreenGoldenMatrix` helper (screen-level, single `themeMode`,
  fresh `MaterialApp` per cell via `renderScreenToPng`) that mirrors the widget
  `renderGoldenMatrix`/`renderScreenGoldenMatrixFull` relationship — completing
  the matrix API surface so every widget-level matrix helper has a screen-level
  counterpart.
- Actual: no `renderScreenGoldenMatrix` in `golden_matrix.dart`; screen tests fall
  back to `renderScreenGoldenMatrixFull` with a 1-element list or hand-rolled
  loops; the `renderScreenToPng` docs omit `textDirection`.

## Code analysis (file:line)

- `packages/flutter_to_image/lib/src/golden_matrix.dart:25` —
  `renderGoldenMatrix(...)` (widget, single-theme) exists.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:72` —
  `renderGoldenMatrixFull(...)` (widget, multi-theme) exists.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:235` —
  `renderScreenGoldenMatrixFull(...)` (screen, multi-theme) exists.
- `packages/flutter_to_image/lib/src/golden_matrix.dart` — **no**
  `renderScreenGoldenMatrix(...)` (screen, single-theme) anywhere.
- `packages/flutter_to_image/lib/flutter_to_image.dart:4-12` — barrel doc-comment
  lists the five matrix helpers but not a single-theme screen variant.
- `packages/flutter_to_image/lib/src/renderer.dart:298` — `renderScreenToPng`
  accepts `textDirection`, but `docs/development/visual-testing.md:84-96` omits it.

## Solidification criteria

A builder can render a screen across `locales × sizes` for a single `themeMode`
using a purpose-built `renderScreenGoldenMatrix` helper, with identical ergonomics
to `renderScreenGoldenMatrixFull` but a scalar `themeMode` instead of a list.

Concretely:
1. Add `renderScreenGoldenMatrix` to `packages/flutter_to_image/lib/src/golden_matrix.dart`:
   takes `Widget Function(Locale locale, ThemeMode theme) screenBuilder`,
   `required ThemeMode themeMode` (scalar), `locales`, `sizes`, and the same
   `pixelRatio`/`textScale`/`brightness`/`textDirection`/`localizationsDelegates`/
   `supportedLocales`/`pathBuilder` as `renderScreenGoldenMatrixFull`; renders each
   `locale × size` cell via `renderScreenToPng` (fresh `MaterialApp`/Overlay per
   cell) and returns `Map<String, Uint8List>`.
2. Package-test it (in `packages/flutter_to_image/test/golden_matrix_test.dart`,
   widget-test group — no Hive, no Riverpod, no golden files: byte assertions
   only, matching the existing package test style): assert it renders one PNG per
   `locale × size` cell (2×2=4) with valid PNG magic bytes and correctly-formed
   `buildGoldenPath` keys; builds a fresh screen per cell (no shared Overlay
   entry); returns an empty map when `locales` or `sizes` is empty; and threads
   `textDirection` (RTL differs from LTR on a direction-sensitive screen).
3. Document `renderScreenGoldenMatrix` in `docs/development/visual-testing.md`
   (API reference + matrix-helper table) and fix the stale `renderScreenToPng`
   signature to include `textDirection`; update the barrel doc-comment in
   `flutter_to_image.dart`.
4. `flutter analyze packages/flutter_to_image/` clean; `flutter test
   packages/flutter_to_image/test/` passes.

Proposed exact golden matrix to add (package-level, single-theme):
`test/goldens/<name>_<locale>_<width>_<theme>.png` for `en`/`es` × `375`/`1200`
× `light` (single theme) — exercised via byte assertions (no committed PNGs).
