# visual-contrast-ratio-checker-missing: flutter_to_image lacks WCAG contrast ratio analysis

Status: claimed by opencode at 2026-10-26T08:11:30Z
## Vision ref

`docs/vision_next_term.md` §1.1 — accessibility checks (contrast, touch-target ≥48dp, semantics labels).
`docs/vision_next_term.md` §1.2 — "unit-tested itself (sizes, locales, themes)".
`docs/development/visual-testing.md` §Accessibility checks / Contrast — "Ensure text/background pairs meet WCAG 2.1 AA contrast (≥ 4.5:1)."

## Closeness assessment

DRIFTING — The `flutter_to_image` package renders PNGs but provides **no** contrast analysis. Agents can look at golden images visually but have no programmatic way to verify WCAG compliance. The vision explicitly lists contrast as an accessibility check the golden-matrix workflow should automate.

## Severity

Major — Without programmatic contrast detection, regressions in dark-theme legibility slip through CI. Agents building UI must manually inspect each golden instead of reading a numeric metric.

## Affected area

- `packages/flutter_to_image/lib/src/` — no contrast module exists
- `docs/development/visual-testing.md` §Accessibility — documents contrast requirements but offers no automated check
- Every screen golden test that uses light/dark themes

## Description

The `flutter_to_image` package renders widgets to PNG headlessly and supports golden matrices (en/es × phone/desktop × light/dark), yet there is **zero** contrast analysis logic. Vision §1.1 lists contrast alongside touch-target and semantics checks as part of the golden-matrix accessibility suite. Without a programmatic contrast checker, agents and CI cannot flag low-contrast text/background pairs automatically — they can only spot them visually.

## Steps to reproduce via student journey

1. Developer adds a dark-themed card component with grey-on-dark-gray text.
2. The widget renders fine under `flutter test` (structural assertion passes).
3. Golden matrix generates `card_en_375_dark.png` — looks unreadable to a human, but CI accepts it because there is no contrast check.
4. Student using the app finds the text impossible to read in dark mode.

## Expected per vision vs Actual

- **Expected:** Golden-matrix workflow produces a contrast score per cell; low-contrast cells trigger a warning. The `flutter_to_image` package includes a `checkContrastRatio` (or similar) function.
- **Actual:** No contrast analysis exists anywhere in `packages/flutter_to_image/`. Tests never assert on contrast. Only manual inspection can catch it.

## Solidification criteria

Add a `lib/src/contrast.dart` module with a WCAG 2.1 AA contrast-ratio calculator (`calculateContrastRatio(Color, Color) → double`) plus a convenience helper (`isAccessibleAA(Color foreground, Color background) → bool`). Include unit tests in `test/contrast_test.dart` (pure color math, no UI). Document in `docs/development/visual-testing.md`.
