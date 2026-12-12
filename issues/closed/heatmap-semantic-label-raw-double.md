# Daily activity heatmap accessibility label renders raw double accuracy ("85.0%")
Status: claimed by opencode-agent at 2026-10-11T13:04:58Z

**Severity:** minor
**Affected area:** Dashboard UI — `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart` (`_semanticLabel`)
**Reported by:** codebase audit

## Description

The heatmap cell's Semantics label interpolates the raw double accuracy:

```dart
return '$dateStr: ${entry.attempts} ${l10n.sessionsLabel}, ${entry.accuracy}%';
```

`DailyTrendEntry.accuracy` is a `double` (e.g. `85.0`), so the accessibility announcement reads "85.0%" instead of "85%". The tooltip two methods above (`_tooltipText`) correctly uses `entry.accuracy.round()`; only the semantics label is raw. This also conflicts with the AGENTS.md i18n/number-formatting rule against raw double user-facing numeric displays.

## Steps to reproduce

1. On the dashboard, enable accessibility (TalkBack/VoiceOver) and focus a heatmap cell with a non-integer accuracy (e.g. 85.0).
2. Compare with the same cell's tooltip.

**Expected vs Actual**

- **Expected:** semantic label announces "85%" (rounded), matching the tooltip.
- **Actual:** semantic label announces "85.0%" (raw double).

## Code analysis

- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:260-266` — `_semanticLabel` uses `${entry.accuracy}%` (raw double).
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:247-258` — `_tooltipText` uses `entry.accuracy.round()` (correct reference implementation).
- `lib/features/dashboard/data/models/dashboard_models.dart` — `DailyTrendEntry.accuracy` is a double.

## Suggested approach

Use `entry.accuracy.round()` in `_semanticLabel` (or the locale-aware `formatPercent` helper per AGENTS.md) so the spoken label matches the tooltip. Add a widget test asserting the Semantics label contains the rounded percent string.
