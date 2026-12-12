# Heatmap weekday letters are hardcoded with an `es`-only ternary

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x2.0_light.png (375px phone, textScale 2.0)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap.build, `dayLabels`, ~lines 111-119)

## Current
The weekday gutter is a hardcoded list with per-letter locale ternaries:
`l10n.localeName == 'es' ? 'L' : 'M'`, `... ? 'X' : 'W'`, `... ? 'V' : 'F'`.
The en golden shows M/W/F and the es golden shows L/X/V, but the Spanish letters
only exist because of this special case - any other locale (or a locale variant
such as `es_419`) silently falls back to English initials. The same widget
already localizes its month labels through `DateFormat.MMM(l10n.localeName)`
(~line 323), so the weekday labels are the only date text that bypasses the
localization stack. This also conflicts with the AGENTS.md i18n rule that
user-facing strings come from `l10n`, never from a hardcoded locale comparison.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`: derive the weekday
letters from the locale instead of a ternary - e.g. `DateFormat.E(l10n.localeName)`
for Monday/Wednesday/Friday (trimmed to the first grapheme), or new ARB keys
`heatmapWeekdayMon/Wed/Fri` with en/es translations. Keep the 7-entry list shape
(`['M', '', 'W', '', 'F', '', '']`) and the empty rows so the grid rows stay
aligned. Do not change the month labels or the cell layout.

## Acceptance
- [ ] Phone 375px en: gutter still reads M / W / F (no visual change)
- [ ] Phone 375px es: gutter still reads L / X / V (no visual change)
- [ ] No `l10n.localeName ==` comparison in the heatmap; adding a third supported locale renders that locale's abbreviated weekday letters without touching Dart code
- [ ] Desktop 1200px+: heatmap lays out without overflow and the labels stay aligned with their rows
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
