# Heatmap month labels sit on the first Monday of the month instead of the week that contains the 1st

Status: claimed by codex-study at 2026-12-12T10:38:14Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-064817-62c88600/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-064817-62c88600/daily_activity_heatmap_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-064817-62c88600/daily_activity_heatmap_en_375_light.png (375px phone)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_computeMonthLabels, ~lines 488-501)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (monthBand label x placement, ~lines 226-251)

## Current
`_computeMonthLabels` walks the week columns and starts a new label when the
*Monday of the week* enters a new month, so a month whose 1st is not a Monday
gets its label up to one full column late. Measured on the 1200px golden
(grid starts at x=24dp, rowPitch 16dp): "Feb" is drawn at x=528px = week 15,
but February 1 2026 is a Sunday and lives in week 14 (the week starting
Jan 26); the same 16dp drift is visible for "Mar" (Mar 1 is a Sunday, label
at week 19 instead of 18) and "Aug" (Aug 1 is a Saturday, label at week 41
instead of 40). Months that start on a Monday (Dec 2025) happen to align,
which is why the band looks right in places and shifted in others. At 375px
the same drift applies to "Aug"/"Sep"/"Oct" once the viewport is scrolled.

## Proposed
Widget-level, in `_computeMonthLabels`: anchor each label on the week that
contains the 1st of the month instead of the first Monday inside it:

```dart
final first = DateTime(firstDayOfWeek.year, firstDayOfWeek.month);
final monthStart = DateTime(first.year, first.month, 1);
final offset = math.max(0, _calendarDaysBetween(startDate, monthStart) ~/ 7);
```

Emit one label per month at that offset (keep the existing `labels[0]` and
`labels.last` year-suffixed overrides). The existing collision guard in
`monthBand` keeps handling overlaps - do not remove it.

## Acceptance
- [ ] Desktop 1200px+: "Feb", "Mar" and "Aug" start above the week column that contains the 1st of the month (en), with the equivalent es labels ("feb", "mar", "ago") - dark theme identical
- [ ] Phone 375px: no label is clipped at either viewport edge and no two labels overlap at either scroll end
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the heatmap goldens)
- [ ] Follows AGENTS.md (hand-written fakes, i18n rules, locale-aware formatting)
