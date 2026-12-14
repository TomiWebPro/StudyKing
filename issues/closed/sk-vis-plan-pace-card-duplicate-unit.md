# Pace card repeats the unit: "Hours/Day 1.0 Hours/Day"

Status: claimed by sk-fixer-5h at 2026-12-13T21:51:21Z
Shard: plan
Screenshots:
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_es_375_light.png (375px phone, es)
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/planner/presentation/widgets/pace_adjustment_card.dart (_PaceAdjustmentCardState.build, lines ~77-80; per-subject branch lines ~128-131)

## Current

The pace row is a `Row` with `Text(l10n.hoursPerDay)` on the left, a `Spacer`, and on the right `'${formatDecimal(_paceHours, ...)} ${l10n.hoursPerDay}'`. Both sides carry the unit, so the row reads `Hours/Day            1.0 Hours/Day` (es: `Horas/día 1,0 Horas/día`). The same pattern repeats for every subject row in the multi-subject branch (`Text(l10n.hoursPerDay)` + `'${...} ${l10n.hoursPerDay}'`). On the same screen the subject-progress tile already uses the compact `1h/day` form (`l10n.hoursPerDayAbbrev`), so the planner shows two different unit styles for the same concept. Content-level, so it reproduces at 375px and 1200px, en and es.

## Proposed

Widget-level fix in `PaceAdjustmentCard`:

- Keep the unit only on the value. Change the leading label to a unit-less, localized caption (add `dailyPace` to both ARBs: "Daily pace" / "Ritmo diario"; in the per-subject branch the subject title above already scopes it, so the row can read just the value, or reuse the same caption).
- For the value, prefer the existing compact helper `l10n.hoursPerDayAbbrev(formatDecimal(...))` so it matches the `1h/day` style used by the subject-progress tile; the Slider `label` can keep the long form since it is transient.
- Do not hardcode English; all strings through `AppLocalizations`.

## Acceptance

- [ ] Phone 375px: pace row shows the unit once (leading label unit-less), en and es, and the value style matches the subject-progress tile's `h/day` form.
- [ ] Desktop 1200px+: single-subject and multi-subject pace rows both render without overflow; no duplicated `Hours/Day`/`Horas/día` text in any subject row.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
