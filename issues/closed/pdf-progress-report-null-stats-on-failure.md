# PDF progress report renders literal "null" stats when overall-stats load fails
Status: claimed by opencode-agent at 2026-10-11T22:13:56Z

## Severity
Low — corrupted exported document on a failure path (JSON/CSV exports handle the same failure correctly)

## Affected area
Core services — `lib/core/services/progress_export_service.dart` (`exportComprehensivePDF`)

## Description
When `_tracker.getOverallStats(studentId)` fails (e.g. attempts box not open, Hive error), the three export paths behave inconsistently:

- JSON export (line 56): `overallStatsResult.data ?? _defaultOverallStats`
- CSV export (line 99): `overallStatsResult.data ?? _defaultOverallStats`
- **PDF export (line 189): `overallStatsResult.data ?? <String, dynamic>{}`** — an empty map

The PDF then interpolates the missing keys directly into the stats table, producing literal `"null"` / `"nulls"` strings:

- line 244: `'${overallStats['totalAttempts']}'` → `"null"`
- line 247: `'${overallStats['avgTimePerQuestion']}s'` → `"nulls"`
- lines 249-251: weekly/daily activity and topics studied → `"null"`

## Steps to reproduce
1. Put the app in a state where `getOverallStats` fails (e.g. attempts box fails to open, or inject a failing `StudyProgressTracker`).
2. Export the comprehensive PDF report.
3. Open the PDF and read the "Overall Statistics" table.

**Expected vs Actual**

- **Expected:** zeros (`0`, `0.0s`, …), consistent with the JSON and CSV exports which fall back to `_defaultOverallStats`.
- **Actual:** the table shows `null`, `nulls`, and `null` for total attempts, average time, weekly activity, daily activity, and topics studied.

## Code analysis
- `lib/core/services/progress_export_service.dart:189` — `final overallStats = overallStatsResult.data ?? <String, dynamic>{};` — the only export path that does not use `_defaultOverallStats` (defined at lines 22-31, used at lines 56 and 99).
- `lib/core/services/progress_export_service.dart:244,247,249-251` — direct string interpolation of map values that are absent from the empty fallback map.
- Note line 246 (`accuracy`) happens to be safe because it goes through `double.tryParse('${…}') ?? 0`.

## Suggested approach
Use the same fallback as the other two formats: `final overallStats = overallStatsResult.data ?? _defaultOverallStats;`. Add a unit test where `getOverallStats` returns `Result.failure(...)` and assert the rendered PDF text/table contains `0` (and not the substring `null`) for the overall-statistics rows.
