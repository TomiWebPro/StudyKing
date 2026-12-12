# StatTile label wraps to two lines in Spanish and makes one KPI tile taller than its siblings

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone, baseline)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/stat_tile.dart (StatTile, label Text ~lines 34-38)
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSummaryRow, ~lines 1109-1115)

## Current
On the 375px practice summary row, the middle KPI tile caption is two lines in Spanish
("Pendientes de" / "Repaso") while the English "Due for Review" and the other two Spanish
captions ("Preguntas Hoy", "Materias") stay on one line. The middle tile is therefore one
line (~16 logical px) taller than its siblings, so the three tiles end at different heights
and the row bottom is ragged. `StatTile` renders the label with no `maxLines` or `overflow`
policy, so any longer translation grows the tile without bound. This is not the already-filed
text-scale overflow: it happens at the default 1.0x scale, purely because the `es` label is
longer than the `en` one. At 1200px the tiles are wide enough that the same label fits on one
line, so the defect is width-dependent.

## Proposed
Widget-level fix in `StatTile` plus a row-level height guarantee:
- Give the label `maxLines: 2, overflow: TextOverflow.ellipsis` (and the value `maxLines: 1`)
  so a translation can never grow a tile past two caption lines.
- In `_buildSummaryRow`, make the row share one height (`IntrinsicHeight` around the `Row`,
  or `CrossAxisAlignment.stretch`) so all three tiles have equal height even when one label
  wraps.
- If the product prefers a single line at 375, shorten the `es` string `dueForReview` to a
  shorter translation ("Por repasar") instead - but the widget should still be capped.

## Acceptance
- [ ] Phone 375px: on `practice_screen_es_375_light.png` all three summary tiles have the same height, and "Pendientes de Repaso" is at most two lines with no clipped glyphs.
- [ ] Desktop 1200px+: on `practice_screen_es_1200_light.png` the label is one line and nothing is ellipsised.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (update the practice `es` golden).
- [ ] Follows AGENTS.md (i18n rules, no `toStringAsFixed`, widget tests with hand-written fakes).
