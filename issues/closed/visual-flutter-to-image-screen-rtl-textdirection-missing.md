# flutter_to_image: screen-level APIs lack textDirection (RTL) support

Status: claimed by flutter-to-image-builder at 2026-10-20T10:22:57Z
## Vision ref

`docs/vision_next_term.md` §1.1 — "Helpers: `renderScreenToPng`, multi-locale
matrix (`en`/`es`), light/dark, phone/desktop widths, text-scale sweep."

Package README (`packages/flutter_to_image/README.md` §3 "Why"):
> "overflow, contrast, density, hierarchy, stale-l10n, desktop width, **RTL
layout**."

## Closeness

DRIFTING. The package ships a `textDirection` parameter on every **widget-level**
rendering API — `renderWidgetToPng`/`renderWidgetToImageResult`
(`packages/flutter_to_image/lib/src/renderer.dart:68`) and `renderGoldenMatrix`
/ `renderGoldenTextScaleSweep` (`golden_matrix.dart:33,80,182`) — and the
package's own test suite exercises RTL rendering for those
(`renderer_test.dart:407`, `golden_matrix_test.dart:398`). But the **screen-level**
APIs — `renderScreenToPng`, `renderScreenToImageResult`,
`renderScreenGoldenMatrixFull`, `renderScreenGoldenTextScaleSweep` — expose no
`textDirection` parameter at all. A consumer rendering a `MaterialApp`-rooted
screen cannot force RTL directionality, and `renderScreenToImageResult`'s
returned `ImageResult.textDirection` is always `ltr` (the default) even when the
locale resolves to an RTL script, making the metadata misleading.

## Severity

Low — no current StudyKing test uses screen-level RTL (StudyKing only ships `en`
and `es`, both LTR). The gap is latent: once RTL locales are added (vision
§1.1 "stale-l10n, desktop width, RTL layout"), screen-level goldens cannot be
rendered in RTL, undermining the accessibility/overflow checks the package is
designed for.

## Affected area

- `packages/flutter_to_image/lib/src/renderer.dart:284-375` —
  `renderScreenToPng` / `renderScreenToImageResult`: no `textDirection` parameter.
  The internal `MaterialApp` resolves directionality from `locale` only; there is
  no explicit override. `renderScreenToImageResult` delegates to
  `renderWidgetToImageResult` (renderer.dart:366) **without** forwarding a
  `textDirection`, so `ImageResult.textDirection` defaults to `ltr`
  regardless of locale.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:232-267` —
  `renderScreenGoldenMatrixFull`: no `textDirection` parameter; calls
  `renderScreenToPng` (golden_matrix.dart:250) which has no such parameter.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:293-325` —
  `renderScreenGoldenTextScaleSweep`: same gap; no `textDirection` parameter,
  calls `renderScreenToPng`.
- `packages/flutter_to_image/test/renderer_test.dart` — no test for screen-level
  `textDirection` (only widget-level RTL tests exist).
- `packages/flutter_to_image/test/golden_matrix_test.dart` — no test for
  screen-level matrix text-direction threading.

## Description

The widget-level `renderWidgetToPng` wraps its input in a `Directionality`
widget (`renderer.dart:169`) controlled by the `textDirection` parameter. For
screen-level rendering, `renderScreenToImageResult` builds a `MaterialApp`
(renderer.dart:345-359) whose own internal `Directionality` is resolved from
`locale`. The `MaterialApp` is then passed as the `widget` to
`renderWidgetToImageResult`, whose outer `Directionality` wrapper (defaulting to
`ltr`) is shadowed by the `MaterialApp`'s internal `Directionality`. As a result:

1. There is no `textDirection` parameter on `renderScreenToPng` /
   `renderScreenToImageResult`, so a consumer cannot force RTL for an LTR locale
   or otherwise explicitly control the text direction at the screen level.
2. The `ImageResult` returned by `renderScreenToImageResult` always reports
   `textDirection.ltr` (renderer.dart:234 — `RenderWidgetToImageResult` is called
   without a `textDirection` argument, so the default `ltr` is used), even when
   `locale: Locale('ar')` resolves to RTL.
3. The screen-level matrix helpers (`renderScreenGoldenMatrixFull`,
   `renderScreenGoldenTextScaleSweep`) have no `textDirection` parameter to
   thread through to `renderScreenToPng`.

## Student impact

When StudyKing adds an RTL locale (e.g. Arabic) per `l10n.yaml` extensibility
(`docs/development/visual-testing.md` §5 encourages LTR/RTL rendering), there
will be no package-level way to render a screen-level golden in RTL to catch
layout regressions (chevron placement, overflow on translated strings,
touch-target alignment). The widget-level `textDirection` parameter exists but
cannot be used at the screen level because the `MaterialApp` overrides it.

Additionally, any golden test inspecting `ImageResult.textDirection` for a
screen-level render gets `ltr` regardless of locale — misleading metadata.

## Steps to reproduce (real student journey)

1. A screen golden test for `DashboardScreen` calls
   `renderScreenToPng(screen, locale: Locale('ar'), ...)`.
2. The `MaterialApp` resolves RTL internally, so the screen *renders* in RTL, but
   the `ImageResult.textDirection` reports `ltr` — mismatched metadata.
3. To render the same screen in LTR for comparison, there is no
   `textDirection` parameter to override; the test must construct a separate
   `MaterialApp` with `locale: Locale('en')` and call `renderWidgetToPng`,
   duplicating all the wrapping boilerplate the screen-level API was meant to
   eliminate.
4. Attempting `renderScreenGoldenMatrixFull` with a locale × size matrix cannot
   inject a `textDirection` for an explicit RTL golden pass.

## Expected per vision vs Actual

- **Expected:** `renderScreenToPng` / `renderScreenToImageResult` accept a
  `TextDirection textDirection` parameter (mirroring `renderWidgetToPng`). When
  provided, it is applied to the `MaterialApp` content via a `Directionality`
  wrapper so that screen-level rendering honours it. `ImageResult.textDirection`
  reflects the requested value. `renderScreenGoldenMatrixFull` and
  `renderScreenGoldenTextScaleSweep` thread `textDirection` through to
  `renderScreenToPng`.
- **Actual:** No `textDirection` parameter exists on any screen-level API;
  `ImageResult.textDirection` is always `ltr`; no screen-level RTL test exists.

## Code analysis

```
packages/flutter_to_image/lib/src/renderer.dart:284-375
  Future<Uint8List> renderScreenToPng(Widget screen, {
    required Size size,
    required Locale locale,
    required ThemeMode themeMode,
    ...
    // NO textDirection parameter
  })

packages/flutter_to_image/lib/src/renderer.dart:366-374
  return renderWidgetToImageResult(
    app,
    size: size,
    pixelRatio: pixelRatio,
    locale: locale,
    themeMode: themeMode,
    textScale: textScale,
    brightness: brightness,
    // textDirection NOT forwarded → defaults to ltr in ImageResult
  );

packages/flutter_to_image/lib/src/golden_matrix.dart:232-267
  renderScreenGoldenMatrixFull(Widget Function(Locale, ThemeMode) screenBuilder, {
    ...
    // NO textDirection parameter
  }) → calls renderScreenToPng (golden_matrix.dart:250) without it

packages/flutter_to_image/lib/src/golden_matrix.dart:293-325
  renderScreenGoldenTextScaleSweep(...) {
    ...
    // NO textDirection parameter
  }) → calls renderScreenToPng without it
```

## Solidification criteria

A test renders a direction-sensitive `Scaffold` (e.g. an `AppBar` with a
leading icon and a trailing `IconButton`) via `renderScreenToPng` with
`textDirection: TextDirection.ltr` and again with `textDirection: TextDirection.rtl`,
and asserts the PNG bytes differ (the leading/trailing icons swap sides).
A separate test asserts that `renderScreenToImageResult` returns
`ImageResult.textDirection == TextDirection.rtl` when `textDirection` is
`rtl`. `renderScreenGoldenMatrixFull` and `renderScreenGoldenTextScaleSweep`
accept and forward a `textDirection` parameter, verified by a unit test that
passes `TextDirection.rtl` and asserts the rendered PNGs differ from the `ltr`
default for a direction-sensitive screen.

Concretely:
1. Add `TextDirection textDirection = TextDirection.ltr` parameter to
   `renderScreenToPng` and `renderScreenToImageResult`.
2. In `renderScreenToImageResult`, wrap the `MaterialApp`'s `builder` child with
   a `Directionality` widget so the requested direction overrides the
   locale-based resolution for screen content.
3. Forward `textDirection` to `renderWidgetToImageResult` so
   `ImageResult.textDirection` is accurate.
4. Add `TextDirection textDirection` to `renderScreenGoldenMatrixFull` and
   `renderScreenGoldenTextScaleSweep`, forwarding it to `renderScreenToPng`.
5. Add tests: RTL vs LTR byte difference for screen renders, `ImageResult`
   metadata, matrix helper thread-through.
