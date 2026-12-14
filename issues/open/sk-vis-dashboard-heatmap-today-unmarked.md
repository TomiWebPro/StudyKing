# Heatmap gives no marker for today and hides the day details it announces

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (weeks() / `_swatch` call ~lines 279-316; default `selected` ~lines 140-145; detail row ~lines 402-409; `_swatch` ~lines 416-448)
- lib/core/constants/app_radius.dart (AppRadius.mark = 2 ~line 7)

## Current
On first paint the trailing-year grid gives no indication of which cell is
today: `_selectedDate` starts null and the only outline in `_swatch` is
`selected ? Border.all(color: ink, width: 2)`, so today's swatch is drawn
exactly like the other six fixture days - a plain 14dp level-4 square
(measured 28x28 device px at 2x with no border). The detail row is also gated
on `_selectedDate != null` (~lines 402-409), even though the container
Semantics `value` already describes `days.last` (today): screen readers hear
today's attempts/accuracy/focus/sessions while sighted users see nothing
until they tap the exact cell. After a tap, the 2dp ink border is the only
state change, and on the near-white dark-mode levels it is the only cue.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`, grid only; keep the
existing axis-label clamp:
- Resolve `todayEntry = days.lastWhere((d) => d.date == today, orElse: () => days.last)`
  and treat it as the default selection: when `_selectedDate == null`, draw a
  1dp `theme.colorScheme.primary` outline on today's cell (inside the swatch,
  so `cellSize`/pitch do not change).
- Render the detail row for that default day as well, so the visible details
  match the Semantics value.
- When another day is tapped, keep the current 2dp ink selection border
  there and leave today's 1dp primary marker in place.
- Both outlines must keep >= 3:1 contrast against the cell fill in light and
  dark (use the ink-derived color for the selection where the fill is
  near-white, primary for today).

## Acceptance
- [ ] Phone 375px: today's cell is visibly marked in light and dark without any tap; tapping another day shows the 2dp selection outline there while today keeps its 1dp marker.
- [ ] Desktop 1200px+: the marker is on the last column's final day and the grid pitch/cell size are unchanged (no layout shift).
- [ ] `es`: the default detail row uses the localized tooltip string and does not overflow at 375px.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
