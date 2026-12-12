# flutter_to_image: golden path builders (`buildGoldenPath`, `buildGoldenPathWithTextScale`) don't support textDirection

Status: claimed by flutter-to-image-builder at 2026-10-20T16:29:06Z
## Vision ref

`docs/vision_next_term.md` §1.1 — "Helpers: `renderScreenToPng`, multi-locale
matrix (`en`/`es`), light/dark, phone/desktop widths, text-scale sweep." and
§1.2 acceptance: "Package ... unit-tested itself (sizes, locales, themes)."

`docs/development/visual-testing.md` §"RTL / text-direction testing" documents
that every screen-level matrix helper "accept and forward `textDirection`" and
instructs builders to force RTL rendering to catch layout-mirroring regressions.
The path builders that generate golden file names do not account for this.

## Closeness assessment

DRIFTING. The package exposes a `textDirection` parameter on every rendering
API (`renderWidgetToPng`, `renderScreenToPng`, and all four matrix/sweep
helpers — `packages/flutter_to_image/lib/src/renderer.dart:68,101,298` and
`packages/flutter_to_image/lib/src/golden_matrix.dart:33,80,244,306,372`), and
the package test suite verifies RTL produces different pixels from LTR at the
widget level (`renderer_test.dart:460`) and screen level (`golden_matrix_test.dart:566`).

However, the two golden-path builder helpers — `buildGoldenPath`
(`packages/flutter_to_image/lib/src/golden_matrix.dart:109`) and
`buildGoldenPathWithTextScale` (`golden_matrix.dart:142`) — accept **no**
`textDirection` parameter. They produce paths of the form
`test/goldens/<name>_<locale>_<width>_<theme>.png` with no direction token.

Consequence: a RTL golden and its LTR counterpart for the same
name × locale × width × theme would resolve to the **same file path**, silently
colliding. The only RTL golden in the repo —
`test/goldens/dashboard_nav_card_en_375_light_rtl.png` — is produced by a
**hand-crafted string** in `test/features/dashboard/presentation/widgets/
dashboard_nav_card_golden_test.dart:170`, not by `buildGoldenPath`. No other
screen has an RTL golden because every consumer must hand-roll the path.

Additionally, the `renderWidgetToPng` API reference in both
`packages/flutter_to_image/README.md` (lines 29-40) and
`docs/development/visual-testing.md` (lines 53-64) omits the `textDirection`
parameter that the code (`renderer.dart:68`) implements — a stale-signatures
doc gap for the very feature this issue targets.

## Severity

Low — no broken user journey today (the one RTL golden uses a manual path),
but the gap prevents the vision's "catch RTL layout regressions" story from
scaling: every new RTL golden test must hand-craft its path instead of using
the standard builder, and the package suite never verifies that `buildGoldenPath`
+ `textDirection` produces distinct, collision-free paths for an RTL sweep.

## Affected area

- `packages/flutter_to_image/lib/src/golden_matrix.dart:109-121` —
  `buildGoldenPath(String name, Locale locale, Size size, ThemeMode theme)`:
  no `textDirection` parameter; returns `..._<theme>.png` with no direction token.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:142-156` —
  `buildGoldenPathWithTextScale(...)`: same gap; returns
  `..._<width>x<scale>_<theme>.png` with no direction token.
- `packages/flutter_to_image/README.md:29-40` — `renderWidgetToPng` signature
  omits `TextDirection textDirection = TextDirection.ltr`.
- `docs/development/visual-testing.md:53-64` — same signature omission;
  §"Golden file path convention" (lines 419-434) lists only locale/width/theme
  tokens, not direction.
- `packages/flutter_to_image/test/golden_matrix_test.dart:16-57` —
  `buildGoldenPath` tests pass no `textDirection`; `buildGoldenPathWithTextScale`
  tests (lines 270-312) likewise omit it.
- `packages/flutter_to_image/test/golden_matrix_test.dart` — the
  `renderGoldenMatrixFull` and `renderGoldenTextScaleSweep` groups have no
  `textDirection` test (only `renderGoldenMatrix`, `renderScreenGoldenMatrix`,
  `renderScreenGoldenMatrixFull`, and `renderScreenGoldenTextScaleSweep` do).

## Description

A builder writing an RTL golden matrix wants to reuse `renderGoldenMatrixFull`
with `textDirection: TextDirection.rtl` and `buildGoldenPath` so that each cell
gets a unique path like `test/goldens/my_screen_en_375_light_rtl.png`. Today
that is impossible:

```dart
final goldens = await renderGoldenMatrixFull(
  widget,
  locales: [const Locale('en')],
  sizes: [const Size(375, 800)],
  themeModes: [ThemeMode.light],
  textDirection: TextDirection.rtl,
  pathBuilder: (locale, size, theme) =>
      buildGoldenPath('my_screen', locale, size, theme), // ← no direction token
);
// Every path is identical to the LTR variant → golden file collision.
```

To avoid the collision the builder must hand-roll the path string (as
`dashboard_nav_card_golden_test.dart:170` does), defeating the purpose of the
shared `buildGoldenPath` convention.

The same problem affects `buildGoldenPathWithTextScale` for text-scale sweep
RTL goldens.

## Steps to reproduce (real student journey)

1. A builder adds an RTL golden to `mentor_screen_golden_test.dart` using
   `renderScreenGoldenMatrixFull` with `textDirection: TextDirection.rtl`.
2. They pass `pathBuilder: (l, s, t) => buildGoldenPath('mentor_screen', l, s, t)`.
3. The resulting RTL paths collide with the existing LTR paths
   (`mentor_screen_en_375_light.png`): `matchesGoldenFile` overwrites or
   mismatches the wrong baseline.
4. The builder must discover this empirically, then abandon `buildGoldenPath`
   and inline a custom `_rtl` suffix path — reintroducing the boilerplate the
   path builder was meant to remove.

## Expected per vision vs Actual in code

- **Expected:** `buildGoldenPath` and `buildGoldenPathWithTextScale` accept an
  optional `TextDirection? textDirection`. When `TextDirection.rtl` is passed,
  the path gains a `_rtl` suffix (e.g.
  `test/goldens/my_screen_en_375_light_rtl.png`), matching the convention
  already used by the dashboard-nav-card RTL golden. When `null` or
  `TextDirection.ltr`, the path is unchanged (backward compatible — LTR is the
  default and needs no suffix).
- **Actual:** No `textDirection` parameter on either path builder; RTL and LTR
  goldens for the same matrix cell produce identical paths.

## Code analysis (file:line)

- `packages/flutter_to_image/lib/src/golden_matrix.dart:109-121` —
  `buildGoldenPath` signature has no `textDirection`, body builds
  `'test/goldens/${name}_${locale.languageCode}_${size.width.toInt()}_$themeName.png'`.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:142-156` —
  `buildGoldenPathWithTextScale` signature has no `textDirection`, body builds
  `'..._${size.width.toInt()}x${scaleName}_$themeName.png'`.
- `packages/flutter_to_image/test/golden_matrix_test.dart:19` —
  first `buildGoldenPath` test; no `textDirection` argument passed anywhere in
  the `buildGoldenPath` group (lines 16-57).
- `packages/flutter_to_image/test/golden_matrix_test.dart:273` —
  first `buildGoldenPathWithTextScale` test; no `textDirection` argument in the
  group (lines 270-312).
- `test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart:170` —
  the one existing RTL golden path, hand-crafted as a string:
  `'test/goldens/dashboard_nav_card_en_375_light_rtl.png'`.
- `packages/flutter_to_image/README.md:29-40` — `renderWidgetToPng` signature
  omits `TextDirection`.
- `docs/development/visual-testing.md:53-64` — API reference signature omits
  `TextDirection`.

## Solidification criteria

- `buildGoldenPath` and `buildGoldenPathWithTextScale` accept an optional
  `TextDirection? textDirection` parameter; when `TextDirection.rtl`, the path
  gains a `_rtl` suffix; when `null` or `TextDirection.ltr`, the path is
  unchanged (backward compatible).
- Package tests in `packages/flutter_to_image/test/golden_matrix_test.dart`
  verify: RTL path differs from LTR/null path; LTR path equals null path;
  `buildGoldenPathWithTextScale` RTL path has `_rtl` suffix; `buildGoldenPathWithTextScale`
  LTR path is unchanged.
- `renderGoldenMatrixFull` with `textDirection: TextDirection.rtl` and
  `buildGoldenPath(..., textDirection: TextDirection.rtl)` produces paths that
  differ from the LTR matrix (no collision).
- README and `docs/development/visual-testing.md` signatures updated to include
  `TextDirection textDirection = TextDirection.ltr` on `renderWidgetToPng`.
- `flutter analyze packages/flutter_to_image/` clean; `flutter test
  packages/flutter_to_image/test/` passes.

Proposed exact golden matrix extension: `test/goldens/<name>_<locale>_<width>_<theme>_rtl.png`
for RTL renders, using the updated `buildGoldenPath`.
