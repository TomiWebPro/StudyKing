# AnimatedBarChart announces hardcoded English Semantics labels
Status: claimed by opencode-fixer at 2026-10-12T09:05:22Z

## Severity
Low — screen-reader announcements for the bar charts are hardcoded English (`'No activity'`, `'$day: $count sessions'`) in every locale, violating the project's i18n requirement that all user-facing strings be localized.

## Affected area
Core widgets + Sessions analytics — `lib/core/widgets/animated_bar_chart.dart` (default Semantics strings); `lib/features/sessions/presentation/widgets/session_analytics.dart` (uses the defaults).

## Description
`AnimatedBarChart` builds its `Semantics` with hardcoded English defaults:

```dart
Semantics(
  label: widget.semanticsLabelBuilder != null
      ? widget.semanticsLabelBuilder!(day, count)
      : isGapWeek ? 'No activity' : '$day: $count sessions',
  value: isGapWeek ? 'No activity' : '$count',
  …
)
```

Two problems:
1. The `label`/`value` **defaults** are hardcoded English.
2. The `value` property is **always** hardcoded English, even when a localized `semanticsLabelBuilder` is supplied (the builder is only consulted for `label`).

`session_analytics.dart:45` builds `AnimatedBarChart` **without** a `semanticsLabelBuilder`, so the "Sessions by day of week" chart announces e.g. `"Mon: 3 sessions"` / `"No activity"` to TalkBack/VoiceOver in every locale. Even `weekly_chart.dart` (which does pass a localized builder for `label`) still announces the English `value` `'No activity'`.

This is the a11y-semantics analogue of the open `heatmap-semantic-label-raw-double` issue, for a different widget.

## Steps to reproduce
1. Set the device language to a comma-decimal / non-English locale (e.g. `es`, `fr`, `de`).
2. Enable TalkBack/VoiceOver and open Sessions → analytics ("Sessions by day of week" chart).
3. Observe the chart announces English strings ("Mon: 3 sessions", "No activity") instead of localized ones.

**Expected vs Actual**

- **Expected:** Semantics `label` and `value` are localized via `AppLocalizations` (e.g. `l10n.noActivity`, `l10n.sessionsLabel`), with the locale-aware day labels the rest of the chart already uses.
- **Actual:** English-only Semantics strings for screen readers.

## Code analysis
- `lib/core/widgets/animated_bar_chart.dart:159-163` — hardcoded `'No activity'` and `'$day: $count sessions'` defaults; `value` never localized.
- `lib/features/sessions/presentation/widgets/session_analytics.dart:45` — `AnimatedBarChart(...)` constructed without `semanticsLabelBuilder`, so the English defaults are used.
- `lib/features/dashboard/presentation/widgets/weekly_chart.dart:53-54, 89-91` — localized builders are passed for `label`, but the widget's hardcoded `value` at `animated_bar_chart.dart:163` still overrides localization for the value announcement.
- Existing localized keys are available for reuse: `l10n.noActivity` and `l10n.sessionsLabel` (used by `weekly_chart.dart`).

## Suggested approach
Localize both `label` and `value`: require (or default) a `semanticsValueBuilder` alongside `semanticsLabelBuilder`, and use `AppLocalizations.of(context)` (the widget already has a `BuildContext`) to build `l10n.noActivity` / `'${l10n.sessionsLabel}: $count'`-style strings when no builder is supplied. Pass a `semanticsLabelBuilder` (and value builder) from `session_analytics.dart`. Add a widget test asserting the `Semantics` label/value use localized strings under a non-English locale.
