# Practice mode grid jumps to 5-up at 732px, making tablet tiles narrower than phone tiles

Status: claimed by codex at 2026-12-12T19:20:29Z
Shard: flows
Screenshots:
- build/screenshots/20261212-160321-5a1ca980/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261212-160321-5a1ca980/practice_screen_es_768_light.png (768px tablet, es)
- build/screenshots/20261212-160321-5a1ca980/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-160321-5a1ca980/practice_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (LayoutBuilder: `wide = constraints.maxWidth >= 700`, columns ternary, ~lines 103-112)
- lib/core/utils/responsive.dart (cardRows ~line 62, listPadding ~line 110)

## Current

`PracticeModeGrid` picks its column count from one switch: `wide ? 5 : (largeText && width < 500 ? 1 : 2)`. With the screen's list padding the threshold is reached at a 732px viewport (content width 700), so:

| viewport | content width | columns | tile width |
|---|---|---|---|
| 375 (xs) | 351 | 2 | 169.5dp |
| 731 (sm) | 699 | 2 | 343.5dp |
| 732 (sm) | 700 | 5 | 130.4dp |
| 768 (sm) | 736 | 5 | 137.6dp |
| 900 (md) | 852 | 5 | 160.8dp |
| 1200+ (lg) | 1024 | 5 | 195.2dp |

Two problems follow:
1. **Tablet tiles are the narrowest in the whole matrix.** At 768 each mode card is 137.6dp wide, 32dp narrower than on a 375 phone (169.5dp), and below the 160dp floor that the now-closed `sk-vis-flows-practice-mode-grid-breakpoint-sizing` targeted. The same fix overshot in the other direction.
2. **A one-pixel cliff at 732px.** Going from 731 to 732 drops the tile from 343.5dp to 130.4dp (2.6x narrower) and adds a row, with no breakpoint reason for the switch to live inside `sm`.

Measured from `practice_screen_en_768_light.png` (2x PNG, dp values): the five card centres are x = 85 / 234 / 384 / 533 / 683dp (5 columns confirmed). "Quick Practice" fits on one title line (y = 769-781.5dp) with its subtitle at y = 792.5dp, while "Spaced Repetition" wraps ("Spaced" y = 769-783dp, "Repetition" y = 788-806dp) and its subtitle only starts at y = 813.5dp. The wrapped card therefore drives the whole row's height (IntrinsicHeight) and its subtitle sits 21dp lower than its neighbours - in `en`, at 1.0x text scale. `es` is longer ("Repetición espaciada"), so it wraps at every width below 840.

The `wide` branch is also checked before `largeText`, so at 768 with 1.5x-2.0x text the tile stays 137.6dp while the text doubles. There is no 768 text-scale golden (the sweep only covers phone/desktop), so this case is never rendered.

## Proposed

Replace the single 700px switch with a width-derived column count that keeps tiles in the 160-240dp band, e.g. `columns = (constraints.maxWidth / 200).round().clamp(2, 5)` (375 -> 2 at 169.5dp, 768 -> 4 at 175dp, 1200 -> 5 at 195.2dp), or a breakpoint ramp 2/3/4/5 for xs/sm/md/lg. Keep the large-text rule by stepping the count down (or keeping the existing 1-column phone branch) instead of letting `wide` win. Widget-level change in `practice_mode_grid.dart` only; `PracticeModeCard` and `cardRows` stay as they are.

## Acceptance
- [ ] Phone 375px: 2 columns at 1.0x, 1 column at 1.5x/2.0x (unchanged)
- [ ] Tablet 768px: at least 160dp tiles (4 columns at 175dp), and no mode title wraps that does not wrap at 375px
- [ ] At the column-change boundary the tile width changes by at most ~25%, never 343dp -> 130dp
- [ ] Desktop 1200/1440/1920: 5 columns, 195dp tiles (unchanged)
- [ ] en and es, light and dark, 1.0x-2.0x text: no clipped titles or subtitles, no overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
