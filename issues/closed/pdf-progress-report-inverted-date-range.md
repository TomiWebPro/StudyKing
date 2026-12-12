# PDF progress report prints the date range inverted (newest → oldest)
Status: claimed by opencode-agent at 2026-10-11T19:46:52Z

## Severity
Low — wrong data in the exported PDF document

## Affected area
Core services — `lib/core/services/progress_export_service.dart` (`exportComprehensivePDF`)

## Description
The "Recent Activity" section of the comprehensive PDF report renders the date range with the arguments swapped:

```dart
l10n.pdfDateRange(
  DateFormat.yMd(l10n.localeName).format(attempts.last.timestamp.toLocal()),
  DateFormat.yMd(l10n.localeName).format(attempts.first.timestamp.toLocal()),
)
```

`pdfDateRange(String start, String end)` renders `'Date range: $start to $end'` (`app_localizations_en.dart:2916`). Attempts are returned by `AttemptRepository.getByStudent` in Hive insertion order (`filterBy` iterates `box.values`), and attempts are inserted chronologically (`MasteryRecorder._persistAttempt` creates them with id `${questionId}_${now.millisecondsSinceEpoch}` at attempt time). Therefore `attempts.first` is the **oldest** attempt and `attempts.last` is the **newest**, but the PDF passes them as (newest, oldest).

## Steps to reproduce
1. Answer at least two questions on different days (e.g. Jan 1 and Jan 10).
2. Export the comprehensive PDF report (Session history → export → comprehensive PDF).
3. Read the "Recent Activity" section.

**Expected vs Actual**

- **Expected:** `Date range: Jan 1, 2026 to Jan 10, 2026` (oldest → newest).
- **Actual:** `Date range: Jan 10, 2026 to Jan 1, 2026` — the range reads backwards.

## Code analysis
- `lib/core/services/progress_export_service.dart:365-368` — `pdfDateRange(…attempts.last…, …attempts.first…)` passes newest first.
- `lib/l10n/generated/app_localizations_en.dart:2916-2918` — `pdfDateRange` template is `'Date range: $start to $end'`, so argument order determines direction.
- `lib/core/data/repositories/attempt_repository.dart:21-26` — `getByStudent` returns `filterBy(...)` results in box (insertion) order; no sort is applied.
- `lib/features/practice/services/mastery_recorder.dart:195-205` — attempts are created with a timestamp-based id at attempt time, so insertion order == chronological order.

## Suggested approach
Swap the arguments so the oldest attempt is the range start:

```dart
l10n.pdfDateRange(
  DateFormat.yMd(l10n.localeName).format(attempts.first.timestamp.toLocal()),
  DateFormat.yMd(l10n.localeName).format(attempts.last.timestamp.toLocal()),
)
```

(Alternatively sort `attempts` by timestamp explicitly before rendering, which also makes the report robust to any future change in repository ordering.) Add a unit test with two attempts on known dates asserting the rendered range string is oldest → newest.
