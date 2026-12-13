# Hours helper splits its range token "(1–24)" across lines at 1.5x/2.0x text scale

Status: claimed by codex-dec13 at 2026-12-13T00:17:26Z
Shard: plan
Screenshots:
- build/screenshots/20261212-205653-e33ccc09/planner_screen_en_1200x1.5_light.png (1200px desktop, 1.5x text)
- build/screenshots/20261212-205653-e33ccc09/planner_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text)
- build/screenshots/20261212-205653-e33ccc09/planner_screen_es_1200x1.5_light.png (1200px desktop, es, 1.5x text)
- build/screenshots/20261212-205653-e33ccc09/planner_screen_es_1200x2.0_light.png (1200px desktop, es, 2.0x text)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (numberField helperText/helperMaxLines, ~lines 472-495; SizedBox(width: 240) for each field, ~line 512)
- lib/l10n/app_en.arb (hoursHelper "Hours each day (1–24)", line 59)
- lib/l10n/app_es.arb (hoursHelper "Horas por día (1–24)", line 59)

## Current
On desktop the Days and Hours/Day fields are fixed at 240dp each while the
type scales with the accessibility setting. At 1.5x and 2.0x the Hours helper
wraps inside its 240dp box exactly at the en dash, producing "Hours each day
(1–" on one line and "24)" on the next (es: "Horas por día (1–" / "24)"), and
the Days helper ("Number of study days" / "Número de días de estudio") wraps
alongside it. The two helper blocks end up as a jumbled multi-line band under
the fields that reads as one sentence, even though the 840dp form column has
hundreds of dp of unused width to the right of the fields. At 1.0x both
helpers fit on one line, so this only appears at raised text scale.

## Proposed
Widget-level change in `study_plan_tab.dart`: at raised text scale let the
Days/Hours row use the available width instead of the fixed 240dp boxes
(e.g. `Expanded` children when `MediaQuery.textScalerOf(context).scale(14) > 21`,
keeping the 240dp cap at 1.0x), and make the range token unbreakable
(non-breaking hyphen U+2011 in both ARB files, or a `WidgetSpan` with
`softWrap: false`). Keep the phone layout (stacked, full-width fields)
unchanged. Scope: widget-level only; no screen chrome or theme changes.

## Acceptance
- [ ] Phone 375px: fields stay stacked full-width and both helpers are readable at 1.0x/2.0x in en and es
- [ ] Desktop 1200px+ at 1.5x/2.0x: "(1–24)" is never split across lines and each helper wraps only at word boundaries (or stays on one line), in en and es
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
