# Practice summary and mastery counts bypass the locale-aware number helpers

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSummaryRow values, ~lines 1093-1121)
- lib/features/practice/presentation/screens/practice_screen.dart (mastery chips, ~lines 1194-1210)
- lib/features/practice/presentation/screens/practice_screen.dart (activity section already uses formatPercent / formatCompactNumber, ~lines 1152-1180)
- lib/core/utils/number_format_utils.dart (formatDecimal / formatCompactNumber)

## Current

The summary card prints its three values with raw string interpolation: `'$_questionsToday'`, `'$totalDue'`, `'${_subjects.length}'` (and the mastery chips do the same with `'$_weakTopicCount …'`). The activity card directly below goes through `formatPercent` / `formatCompactNumber` with `l10n.localeName`. Dart integer interpolation never inserts grouping separators and ignores the locale, so once a counter reaches four digits (plausible for questions answered today or due counts) the same screen shows `1234` next to locale-formatted activity numbers - and in `es` a properly formatted count would read `1.234`. AGENTS.md explicitly requires locale-aware number formatting for user-facing numeric displays.

## Proposed

Route the summary values and chip counts through `lib/core/utils/number_format_utils.dart` with `l10n.localeName`, e.g. `formatDecimal(n.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)` (or `formatCompactNumber` if K/M is preferred), and compose the mastery chips from an ARB plural/count string instead of `'$count $label'` concatenation. Scope: screen-level (`practice_screen.dart`); no layout change intended.

## Acceptance

- [ ] Phone 375px and desktop 1200px+: summary values render through the locale helper; with a 4-digit fixture count, `en` shows `1,234` and `es` shows `1.234` (or the chosen compact form) without overflow
- [ ] Mastery chips keep their current visual size and use an ARB-provided plural string
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
