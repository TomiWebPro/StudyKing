# Heatmap month band drops the month right after the opening year label

Status: claimed by codex-study at 2026-12-12T10:38:14Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-061623-4fbea8b7/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-061623-4fbea8b7/daily_activity_heatmap_en_1200_dark.png (1200px desktop, dark)
- build/screenshots/20261212-061623-4fbea8b7/daily_activity_heatmap_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (monthBand collision guard, ~lines 226-251)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_computeMonthLabels, ~lines 479-513)

## Current
At desktop width the month band reads "Oct 2025   Dec   Jan   Feb ..." - November is missing entirely (es: "oct 2025   dic ...", "nov" missing). The opening label is formatted with `DateFormat.yMMM` ("Oct 2025", ~93px wide at the golden scale) while the November label starts only two weeks (~32px) later, so the guard `if (i > 0 && start <= 0 && x < monthWidths.first + 2) continue;` silently drops November instead of resolving the overlap. The same collision recurs whenever the trailing-year range starts within ~6 weeks of the next month, i.e. for most start dates, not just this fixture.

## Proposed
Widget-level, in `monthBand`/`_computeMonthLabels`: never discard a month because of the year suffix. Preferred: make the x position non-final and shift the colliding label instead of skipping it:

```dart
var x = math.min(monthLabels[i].offset * rowPitch, gridWidth - width);
if (i > 0 && start <= 0 && x < monthWidths.first + 2) {
  x = monthWidths.first + 2;
}
if (x < start || x + width > right) continue;
```

Alternatives if the shift makes the band too dense: use a compact year form for the opening label (e.g. `"Oct ’25"` ≈ 60px, which fits before the 64px November column), or keep the plain month label at the start and attach the year to the first following label that has room. Keep the existing viewport-boundary guard ("never draw part of a word") unchanged.

## Acceptance
- [ ] Phone 375px: no month label disappears and no two labels overlap at either scroll end (en and es)
- [ ] Desktop 1200px+: the band shows Oct 2025, Nov, Dec, Jan ... (en) and oct 2025, nov, dic ... (es) with ≥2px between adjacent labels; dark theme identical
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the heatmap goldens)
- [ ] Follows AGENTS.md (hand-written fakes, i18n rules; locale-aware formatting for any changed text)
