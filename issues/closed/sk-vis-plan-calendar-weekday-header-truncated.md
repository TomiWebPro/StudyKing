# Calendar weekday headers are ellipsized at phone width

Status: claimed by codex at 2026-12-12T19:16:31Z
Shard: plan
Screenshots:
- build/screenshots/20261212-121649-2b0cb1ed/planner_calendar_en_375_light.png (375px phone)
- build/screenshots/20261212-121649-2b0cb1ed/planner_calendar_es_375_light.png (375px phone, es)
- build/screenshots/20261212-121649-2b0cb1ed/planner_calendar_en_1200_light.png (1200px desktop)

Source:
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (_buildDayHeaders, ~lines 141-168)

## Current

The seven weekday headers are full weekday names (`DateFormat.EEEE`) each inside a 1/7-width column (~53 logical px at 375px). At phone width the longest names fill the whole column and are clipped by `maxLines: 2` + `TextOverflow.ellipsis`: measured from the PNG at 2x, the "Wednesday" column's glyphs span the full 107 px column in en and 104/107 px for "miércoles" in es, i.e. they render as truncated fragments ("Wednes…", "miérco…") instead of readable labels. At 1200px the same names fit comfortably, so this is a phone-width-only defect.

## Proposed

Widget-level change only: use abbreviated localized weekday names with `DateFormat.E(l10n.localeName)` (e.g. "Mon", "mié.") instead of `DateFormat.EEEE`, set `maxLines: 1`, and keep `TextOverflow.ellipsis` as a guard. Keep the Monday-first ordering. If a locale still overflows, drop from `bodySmall` to `labelSmall` for the header row. No layout change at desktop.

## Acceptance

- [ ] Phone 375px: all 7 weekday headers fully visible without ellipsis, en and es, light and dark
- [ ] Desktop 1200px+: headers still localized and centered, spacing unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (locale-aware DateFormat via `l10n.localeName`, no hardcoded English weekday names)
