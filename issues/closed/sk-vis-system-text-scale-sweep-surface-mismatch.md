# Widget text-scale sweeps render on a taller surface than their own baseline, masking overflow

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375x120 logical baseline)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375x1.0_light.png (375x160 logical sweep; x1.0 is not identical to the baseline)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375x450 logical baseline)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375x1.0_light.png (375x1000 logical sweep; mostly empty canvas)
Source:
- test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart (matrix `Size(375, 120)` line 46; text-scale sweep `Size(375, 160)` line 77)
- test/features/dashboard/presentation/widgets/summary_row_golden_test.dart (matrix `Size(375, 450)` line 41; text-scale sweep `Size(375, 1000)` line 71)

## Current
Each widget's text-scale sweep renders on a different surface than its own 1.0 baseline: the nav card baseline is 375x120 but the sweep is 375x160 (+33%), and the summary row baseline is 375x450 but the sweep is 375x1000 (+122%). This makes the x1.0 sweep useless as a control: the nav-card x1.0 PNG differs from its baseline in 9560 pixels of the shared area and its content extends to y=312 of 320 device px (a second card row is laid out), while the summary-row x1.0 content is identical but sits on 550 logical px of extra empty canvas. Worse, the sweep is the only large-text guard for these widgets, and it gives the widget far more vertical room than the real slot - so vertical overflow at 1.5x/2.0x (the exact regression the sweep is meant to catch) is hidden by the taller canvas instead of being visible in the golden.

## Proposed
Test-level change, no production UI change:
- Reuse one size constant per widget in both the matrix and the sweep (e.g. `const navCardSize = Size(375, 120)` and `const summaryRowSize = Size(375, 450)`), so the sweep exercises the same layout as the baseline.
- Add an explicit assertion that the x1.0 sweep output equals the matrix baseline (pixel equality), so the control can never silently drift again.
- If 2.0x content genuinely needs more height, let the golden capture the overflow at the baseline size and fix the widget (or split the fixture), rather than enlarging the canvas.

## Acceptance
- [ ] Phone 375px: nav-card x1.0 sweep is pixel-identical to the 375x120 baseline (asserted in the test, not just by eye)
- [ ] Phone 375px: the 2.0x sweeps for nav card and summary row render on the same surfaces as their baselines, so any clipping/overflow is visible in the PNG
- [ ] Summary-row sweep no longer renders on a 1000dp canvas
- [ ] No `flutter analyze` warnings; affected golden tests pass
- [ ] Follows AGENTS.md (hand-written fakes, i18n rules)
