# Weekly chart weekday labels collapse to ambiguous single letters

Status: claimed by sk-fixer-5h at 2026-12-13T21:54:40Z
Shard: plan
Screenshots:
- build/screenshots/20261213-024214-88de2320/planner_populated_progress_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/planner_populated_progress_es_375_light.png (375px phone, es)
- build/screenshots/20261213-024214-88de2320/planner_populated_progress_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-024214-88de2320/planner_populated_progress_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/planner/presentation/widgets/progress_overlay_widget.dart (ProgressOverlayWidget._buildWeeklyChart, lines ~138 and ~190)

## Current

The weekday row under the Weekly bar chart is built with `DateFormat.E(l10n.localeName)` and then truncated with `.substring(0, 1)` (line 190). That produces one letter per day, so labels are ambiguous and collide: in `en` Tue/Thu are both "T" and Sat/Sun are both "S"; in `es` martes and miércoles are both "m", and sábado/domingo both become "s"/"d". The chart is therefore unreadable without counting columns, and worse in `es`. The defect is content-level, so it shows at both 375px and 1200px, light and dark, and grows with text scale (a single glyph still fits, but the meaning is lost).

## Proposed

Widget-level fix in `ProgressOverlayWidget`:

- Replace the hard `substring(0, 1)` with the locale's short weekday (`DateFormat.E(l10n.localeName)` already returns e.g. "Mon"/"lun"), rendered inside a `FittedBox(fit: BoxFit.scaleDown)` with a small horizontal padding so 7 columns still fit at 375px and at 2.0x text scale.
- Add a `Semantics` label that includes the weekday name (e.g. `'${weekday.format(day.date)} ${l10n.minutesValue(...)}'`) so screen readers get the full day name even if the visual label is abbreviated.
- Do not hardcode English abbreviations; keep everything from `DateFormat` with `l10n.localeName`.

## Acceptance

- [ ] Phone 375px: weekday row shows distinct locale short names (en: Mon Tue Wed Thu Fri Sat Sun; es: lun mar mié jue vie sáb dom), no two identical labels, no overflow at 1.0x, 1.5x, 2.0x text scale.
- [ ] Desktop 1200px+: same labels, chart row stays centered under the bars with no layout shift between en and es.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
