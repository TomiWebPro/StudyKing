# flutter_to_image never verifies locale flows through to locale-distinct pixels (en vs es fidelity untested)

Status: claimed by sk-flutter-to-image-builder at 2026-10-20T19:25:43Z
## Vision ref

`docs/vision_next_term.md` §1.1: helpers including "multi-locale matrix (`en`/`es`)"
so tests and agents can *see* the UI and optimise "stale-l10n" regressions. §1.2
acceptance: "Package renders a representative screen to PNG … **unit-tested itself
(sizes, locales, themes)**."

## Closeness assessment

DRIFTING. The package renders locale-distinct PNGs correctly today because
`renderWidgetToPng`/`renderScreenToPng` thread `locale` into a `Localizations`
wrapper (`packages/flutter_to_image/lib/src/renderer.dart:144-152`) and
`renderScreenToPng` passes `locale` to its `MaterialApp` (`packages/flutter_to_image/lib/src/renderer.dart:358`).
But the package's own test suite **never asserts** that `Locale('es')` vs
`Locale('en')` produces *different* pixels for the *same* localized widget.
The headline "multi-locale matrix (en/es)" is therefore untested at the fidelity
level it promises. A refactor that drops the `locale` argument (e.g. plumbing it
to `Localizations` behind a wrong null-check) would silently make every `es`
golden byte-identical to its `en` counterpart — exactly the stale-l10n regressions
the package exists to catch would go undetected. The only locale-related test,
`renderer_test.dart:315` "different locales render without error", compares
`Text('Hello')` (en) vs `Text('Hola')` (es) — two *different hardcoded strings*,
not the same localized widget rendered under two locales, so it proves nothing
about locale fidelity. Every matrix test
(`golden_matrix_test.dart` `renderGoldenMatrix`/`renderGoldenMatrixFull`/
`renderScreenGoldenMatrix`/`renderScreenGoldenMatrixFull`/`renderScreenGoldenTextScaleSweep`)
uses English-only content (`Text('Matrix')`, `Text('Demo')`) with no localized
string and no en≠es byte assertion.

## Severity

Medium — no broken user journeys today; the wiring is correct. But the package
explicitly claims "unit-tested itself (locales)" while leaving the single most
important locale guarantee (en vs es actually differ) unverified. This stalls
the §1 goal of letting agents "see ... stale-l10n" because there is no package
level guarantee that a locale actually changes pixels.

## Affected area

- `packages/flutter_to_image/test/renderer_test.dart` (no en≠es fidelity assertion)
- `packages/flutter_to_image/test/golden_matrix_test.dart` (no en≠es fidelity assertion)
- `docs/development/visual-testing.md` "Localisation verification" section asserts en
  goldens show Spanish strings, but nothing in the *package* test suite enforces
  that the locale parameter can actually produce locale-distinct pixels.

## Description

`renderWidgetToPng`/`renderScreenToPng`/`renderScreenGoldenMatrixFull` accept a
`locale` and (when `localizationsDelegates` + `supportedLocales` are supplied)
wrap the widget in a `Localizations` widget keyed on that locale. The package
tests exercise the happy path (no crash, valid PNG magic bytes, distinct paths)
but never render **one** locale-aware widget under **two** locales and assert the
bytes differ. Contrast with the main-repo screen goldens
(`test/features/*/…/*_golden_test.dart`), which DO render `en` and `es` and rely
on the package to surface differences — yet the package itself has no test
guaranteeing it can.

## Steps to reproduce (finder pass)

1. Read `packages/flutter_to_image/test/renderer_test.dart` → search for any
   assertion `expect(es, isNot(equals(en)))` on rendered PNGs of the *same*
   widget → none exists.
2. Read `packages/flutter_to_image/test/golden_matrix_test.dart` → search for any
   en≠es byte-difference assertion → none exists.
3. Conclude: the locale parameter's only tested effect is "does not crash."

## Expected per vision vs Actual in code

- Expected: a package test that renders the *same* locale-aware widget under
  `Locale('en')` and `Locale('es')` (via a deterministic `LocalizationsDelegate`)
  and asserts the resulting PNG bytes **differ**, for at least
  `renderWidgetToPng`, `renderScreenToPng`, and `renderScreenGoldenMatrixFull`.
  This proves the multi-locale matrix cannot silently collapse en/es.
- Actual: no such test; locale fidelity is untested.

## Code analysis (file:line)

- `packages/flutter_to_image/lib/src/renderer.dart:144-152` — `locale` is wrapped
  into `Localizations` only when all three of `locale`/`localizationsDelegates`/
  `supportedLocales` are non-null; nothing in tests asserts this changes pixels.
- `packages/flutter_to_image/lib/src/renderer.dart:357-374` — `renderScreenToPng`
  builds a `MaterialApp` with `locale: locale`; no en≠es pixel test.
- `packages/flutter_to_image/test/renderer_test.dart:315` — "different locales
  render without error" uses `Text('Hello')` vs `Text('Hola')` (different strings,
  not same-widget-localized); asserts only `isNotEmpty`.
- `packages/flutter_to_image/test/golden_matrix_test.dart:123-152,252-284,647-677`
  — matrix tests use English-only widget content; no en≠es byte assertion.

## Solidification criteria

- Add a hand-written `LocalizationsDelegate` test fixture (a fake, per AGENTS.md)
  whose `load()` returns a distinct `title`/`subtitle` per locale (en: "Hello"/
  "World"; es: "Hola"/"Mundo") — fully deterministic, no dependency on the app's
  `AppLocalizations` (the package must not import the app).
- Add a widget test (separate file `test/locale_fidelity_test.dart`, per AGENTS.md
  unit-vs-widget separation) asserting that for the *same* locale-aware widget:
  - `renderWidgetToPng` at en ≠ es bytes (locale flows through `Localizations`).
  - `renderScreenToPng` at en ≠ es bytes (locale flows through `MaterialApp`).
  - `renderScreenGoldenMatrixFull` produces en and es entries whose bytes differ.
- Each test keeps the existing invariants: valid PNG magic bytes, non-empty, and
  distinct paths from `buildGoldenPath`. No Hive I/O; no emulator/GPU/network.

Proposed to add (no new public API; test-only): en/es fidelity coverage under
`packages/flutter_to_image/test/locales_fidelity_test.dart`.
