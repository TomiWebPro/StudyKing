# Locale-unaware numbers, plurals, and time labels in presentation widgets

Status: open

## Severity
Minor — no crash; wrong-but-harmless rendering for `es` (and other comma-decimal/12h locales).

## Audit source
Read-only code audit, i18n (Dec 2026).

## Affected area
- `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart:263,274` — `'${_currentIndex + 1} / ${_questions.length}'`, `Text('$_correctCount ${l10n.correct}')`. Raw `$int` renders invariant digits (in `es`, thousands group with `.`, e.g. `1.000`). The file already imports `formatDecimal` (used at :238,:247) — use it here too.
- `lib/features/subjects/presentation/widgets/subject_stats_tab.dart:308` — `Text('${l10n.mastered} ${data.masteredCount} / ${data.totalTopics}')`, while adjacent line 310 correctly uses `formatPercent(progress * 100, l10n.localeName, …)`. Fix: `formatDecimal(count.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)` for both counts.
- `lib/core/widgets/practice_performance_card.dart:116,125,155,164` — `'${session.questionsAnswered}'`, `'${session.correctAnswers}/${session.questionsAnswered}'`, while percentages in the same card correctly use `formatPercent(…, l10n.localeName)` (:66,:134,:173). Inconsistent within the card; fix with `formatDecimal(…, minFractionDigits: 0, maxFractionDigits: 0)`.
- `lib/core/widgets/animated_bar_chart.dart:167,175-177` — `'$day: $count ${l10n?.sessionsLabel ?? 'sessions'}'`, `message: '$count'`, `Text('$count')`. Widget already holds nullable `l10n` (:119) with correct fallbacks but never formats numbers (affects tooltips + screen-reader semantics). Fix: `formatDecimal(count.toDouble(), l10n?.localeName ?? 'en', minFractionDigits: 0, maxFractionDigits: 0)` (+ import `number_format_utils`).
- `lib/features/settings/presentation/settings_screen.dart:929,952` — `Text('$d ${l10n.days}')` renders "1 Days" / "1 Días" (should be "1 día"). Arb metadata shows parameterized day-count keys exist elsewhere; use the ICU-plural day function (or add one, e.g. `durationDays(count)`) plus `formatDecimal` for `d`.
- `lib/features/settings/presentation/settings_screen.dart:2386,2396,2415` — `Text('${h.toString().padLeft(2, '0')}:00')`: `en-US` users expect "2:00 PM", not "14:00" (`es` uses 24h so is unaffected — the asymmetry is the bug). Fix: `DateFormat.jm(l10n.localeName).format(...)` constructed from the hour.

## How to resolve
Apply the per-site fixes above using `lib/core/utils/number_format_utils.dart` helpers with `l10n.localeName`; add `es`-locale widget assertions for at least the cards (performance card, subject stats header, bar-chart tooltip).

## Acceptance criteria
- [ ] `es` renders grouped digits, correct plural ("1 día"), and 12h times where appropriate (widget tests).
- [ ] No new `toStringAsFixed`/raw-interpolation in touched files; `flutter analyze` clean.

## Related findings
`mermaid-chart-hardcoded-english`.
