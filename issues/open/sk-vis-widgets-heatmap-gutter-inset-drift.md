# Heatmap weekday gutter drifts right by the unallocated week remainder

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-021919-6332bf1a/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261214-021919-6332bf1a/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261214-021919-6332bf1a/daily_activity_heatmap_en_375x2.0_light.png (375px phone, text scale 2.0)
- build/screenshots/20261214-021919-6332bf1a/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap, grid `Row(mainAxisAlignment: MainAxisAlignment.end)`, ~line 393; `stripWidth`, ~lines 199-201)

## Current

The weekday gutter does not align with the section header, and its inset changes with width, text scale and locale. Measured on the 2x goldens: at 375px the day-label ink starts 7dp right of the "Daily Activity" header's leading edge in en and 10.5dp in es, while at 1200px it is within 1dp of the header. The cause is that the grid `Row` is end-aligned and `stripWidth` is floored to whole weeks (`floor(available / weekPitch) * weekPitch`), so the leftover `available - stripWidth` (0 to one week pitch) is inserted *before* the labels. Because `dayWidth` depends on the locale's widest letter and `weekPitch` on the text scale, the gutter shifts by a different amount on every width/locale combination, and at 375px it is visibly indented relative to the header and the month band.

This is distinct from `sk-vis-widgets-heatmap-gutter-not-floored` (cell gap vs pitch) and `sk-vis-system-heatmap-weekday-gutter-row-offset` (which letter maps to which row): here the pitch and row mapping are correct, only the horizontal anchor of the label column moves.

## Proposed

Widget-level, in `daily_activity_heatmap.dart`: keep the strip flush with the card's end edge but stop pushing the labels, e.g.

```dart
Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Column(/* weekday labels */),
    const SizedBox(width: 4),
    Expanded(
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SizedBox(width: stripWidth, child: /* scroll view */),
      ),
    ),
  ],
)
```

This absorbs the remainder between the labels and the strip instead of before the labels, is direction-aware (gutter follows the header in RTL too), and leaves `weekPitch`, `rowPitch`, the palette, the month band and the reversed scroll offset untouched.

## Acceptance
- [ ] Phone 375px en and es: the weekday gutter's leading ink is within 1dp of the "Daily Activity" header's leading edge
- [ ] Phone 375px at text scale 2.0: same alignment holds, no clipping
- [ ] Desktop 1200px+: unchanged (gutter aligned, strip still flush with the card's end edge, month band and scroll behaviour intact)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
