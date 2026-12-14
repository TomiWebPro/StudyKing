# Every 1.0x golden is exported twice - 20 of the 86 PNGs in this run are byte-identical copies

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375_light.png (375px phone)
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375x1.0_light.png (375px phone, byte-identical copy)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375x1.0_dark.png (375px phone, dark, byte-identical copy)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_1200x1.0_light.png (1200px desktop, byte-identical copy)
Source:
- test/helpers/visual_goldens.dart (visualMatrix sweep loop, ~lines 102-114; it already asserts `if (scale == 1) expect(scaled, orderedEquals(png));`)

## Current
For each sweep size the matrix renders text scale 1.0 a second time and writes it under the
`..._x1.0_...` name even though it is the same image as the baseline. `md5sum` over this run:
86 PNGs, only 66 unique hashes - 20 exact duplicate pairs, all of them the 1.0x files
(nav card 375, summary 375/1200, heatmap 375/1200, en/es x light/dark). The equality is already
asserted in memory at line 110, so the extra files add zero coverage, double the bytes for those
variants, and make every scout's PNG list ~30% larger with identical images to re-read (the relay
pays for that per run).

## Proposed
Test-harness-level in `visual_goldens.dart`: when `scale == 1`, keep the `orderedEquals`
assertion but skip `expectVisualGolden` (or export only the `x1.0` name for sweep sizes and not
the baseline). Regenerate the run so LATEST contains one PNG per
(widget, locale, size, scale, mode) combination.

## Acceptance
- [ ] Phone 375px: no `..._x1.0_...` PNG is written that duplicates its baseline; each variant exists exactly once.
- [ ] Desktop 1200px+: same, and every non-1.0 variant (1.5x, 2.0x) is unchanged and still exported.
- [ ] The scale-1 equality assertion still runs; no `flutter analyze` warnings; golden tests pass.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
