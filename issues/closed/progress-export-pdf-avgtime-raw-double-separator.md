# User-facing PDF progress report renders `avgTimePerQuestion` with a raw period decimal separator
Status: claimed by opencode-agent at 2026-10-12T03:34:10Z

**Severity:** minor
**Affected area:** Core services — `lib/core/services/progress_export_service.dart` (`exportComprehensivePDF`)
**Reported by:** codebase audit

## Description

AGENTS.md i18n conventions: *"Never use `toStringAsFixed()` for user-facing numeric displays… use the locale-aware helpers"* and *"**PDF exports** should use the user's locale (they are user-facing documents)."*

The PDF progress report's overall-statistics table formats every numeric cell with the locale-aware helpers — except the average-time-per-question cell, which interpolates the raw number:

```dart
[l10n.avgTime, '${overallStats['avgTimePerQuestion']}s'],
```

`'$double'` calls `toString()`, which always emits a period separator. For es-locale users a fractional value renders as `12.5s` instead of `12,5s`, inconsistent with the adjacent cells in the same table (`formatPercent(...)` at line 246 and `formatDecimal(..., l10n.localeName)` at line 248).

`avgTimePerQuestion` is typed as a double in the stats map (`lib/core/services/progress_export_service.dart:26` initializes it to `0.0`), so fractional values are possible; even `0.0` renders as `0.0s`.

## Steps to reproduce

1. Set the app language to Español.
2. Dashboard → export → PDF progress report.
3. Open the "Overall Statistics" table.

**Expected vs Actual**

- **Expected:** the average-time cell uses `formatDecimal(_toDouble(overallStats['avgTimePerQuestion']), l10n.localeName)` + a localized `"s"` unit, e.g. `12,5 s`.
- **Actual:** raw interpolation, e.g. `12.5s` (period separator regardless of locale).

## Code analysis

- `lib/core/services/progress_export_service.dart:247` — `[l10n.avgTime, '${overallStats['avgTimePerQuestion']}s']` inside the PDF table built by `exportComprehensivePDF` (method at line 180; PDF document created at line 8).
- `lib/core/services/progress_export_service.dart:246,248` — neighboring cells correctly use `formatPercent(..., l10n.localeName)` / `formatDecimal(..., l10n.localeName)`.
- `lib/core/services/study_progress_tracker.dart:92` — writes `'avgTimePerQuestion': (avgTimePerQuestion / msPerSecond).round()` (int) into the same stats map, so the value may be int or double depending on path — both flow into the raw interpolation.

## Suggested approach

Replace line 247 with a locale-aware format, e.g.:

```dart
[l10n.avgTime, '${formatDecimal(_toDouble(overallStats['avgTimePerQuestion']), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 1)}s'],
```

(`_toDouble` already exists in this file for the `totalStudyTimeHours` cell.) CSV exports must stay invariant — only the PDF cell changes.
