# Heatmap tooltip uses hardcoded English minute unit ("30m") in every locale

Status: claimed by codex-study at 2026-12-12T10:38:13Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-102658-7b9c92c3/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261212-102658-7b9c92c3/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261212-102658-7b9c92c3/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_tooltipText, ~lines 458-469; _semanticLabel, ~lines 471-477)
- lib/l10n/app_es.arb (heatmapTooltip, ~line 3033)
- lib/l10n/app_en.arb (heatmapTooltip, ~line 3033)

## Current
`_tooltipText` builds the focus time with a hardcoded English unit:

```dart
final focusMinutes = entry.focusSeconds ~/ 60;
final focusStr = focusMinutes > 0 ? '${focusMinutes}m' : '0m';
```

and passes it into the localized template `heatmapTooltip`:
`"{date}: {attempts} preguntas, {accuracy}% precisión, {focusTime} enfoque, {sessions} sesiones"`.

So in Spanish the tooltip (long-press/hover on any heatmap cell, shown in the widget golden above) reads `… 30m enfoque …` instead of `30 min enfoque`. The same string is reused by `_semanticLabel`, so a Spanish screen reader also announces the English `m` unit in the selected-day readout and cell semantics. Every other component of that sentence is localized (date via `DateFormat.yMMMd(l10n.localeName)`, template via ARB), which makes the one English abbreviation stand out - and it violates the AGENTS.md i18n rule that user-facing units go through l10n/number formatting helpers.

## Proposed
Widget/string-level, no layout change: add a short-minutes string to both ARBs, e.g.
`"minutesShort": "{minutes} min"` (es) and `"minutesShort": "{minutes}m"` (en), then use
`final focusStr = l10n.minutesShort('$focusMinutes');` in `_tooltipText` (keep `'0m'`/`'0 min'` for zero by passing 0 through the same string). If `lib/core/utils/time_utils.dart` already exposes a localized duration helper, reuse it instead. Regenerate the localizations afterwards.

## Acceptance
- [ ] Phone 375px es: long-pressing a heatmap cell with focus time shows `X min enfoque` (not `Xm`), and the selected-day readout below the legend shows the same string.
- [ ] Desktop 1200px+ en: tooltip still reads `Xm focus`; heatmap golden layout unchanged (no clipping/overflow in the band, grid or legend).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (update the tooltip expectation in the heatmap widget test).
- [ ] Follows AGENTS.md (user-facing units via l10n/number_format_utils, no hardcoded English strings).
