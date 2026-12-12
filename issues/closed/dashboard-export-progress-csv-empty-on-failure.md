# Dashboard "Export progress CSV" shares an empty CSV on failure with no error feedback
Status: claimed by opencode-agent at 2026-10-12T02:14:32Z

## Severity
Low-medium — when `exportProgressCSV` fails, the share sheet is opened with an empty CSV file and no error is shown; the user cannot distinguish a successful export from a failed one and shares a garbage file.

## Affected area
Dashboard — `lib/features/dashboard/presentation/widgets/export_section.dart` (`_exportProgressCSV`).

## Description
```dart
final csvResult = await tracker.exportProgressCSV(studentId);
if (!context.mounted) return;
final csv = csvResult.data ?? '';
await SharePlus.instance.share(
  ShareParams(
    files: [XFile.fromData(Uint8List.fromList(utf8.encode(csv)), …)],
    …
  ),
);
```

`StudyProgressTracker.exportProgressCSV` returns `Result<String>` and returns `Result.failure` whenever the inner stats/trend/badges queries fail (`lib/core/services/study_progress_tracker.dart:538+`). On failure, `csvResult.data` is `null`, so `csv` becomes `''` and an **empty** CSV is shared via the system share sheet — with no SnackBar, no error state, nothing. The `catch` below only handles thrown exceptions, which the Result-based API does not throw for query failures.

(Sibling exports in the same file handle this correctly by checking `Result` — e.g. `session_export_service.dart` gates sharing on `result.isSuccess`.)

## Steps to reproduce
1. Open Dashboard → export section → "Export progress CSV" and confirm.
2. Make one of the underlying queries fail (e.g. sessions box not open so `getOverallStats` fails).
3. Observe: the share sheet opens with an empty `studyking_progress_….csv`; no error message is shown anywhere.

**Expected vs Actual**

- **Expected:** on `Result.failure`, log with `_logger.w`, show the `exportFailed` SnackBar (the `catch` branch already has the right UX), and do not open the share sheet.
- **Actual:** an empty CSV is silently shared; failure is indistinguishable from success.

## Code analysis
- `lib/features/dashboard/presentation/widgets/export_section.dart:284` — `final csv = csvResult.data ?? '';` converts failure into empty string.
- `lib/features/dashboard/presentation/widgets/export_section.dart:285-292` — share proceeds unconditionally with the (possibly empty) CSV.
- `lib/core/services/study_progress_tracker.dart:538-583` — `exportProgressCSV` returns `Result.failure` on inner query failures (stats/trend/badges) and on exceptions.
- `lib/features/dashboard/presentation/widgets/export_section.dart:293-300` — the `catch` branch shows `l10n.exportFailed(...)`, i.e. the intended error UX exists but is unreachable for Result failures.

## Suggested approach
```dart
final csvResult = await tracker.exportProgressCSV(studentId);
if (!context.mounted) return;
if (csvResult.isFailure) {
  _logger.w('Progress CSV export failed', csvResult.error);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
  );
  return;
}
final csv = csvResult.data!;
```
Add a widget test with a fake `StudyProgressTracker` whose `exportProgressCSV` returns `Result.failure`, asserting `SharePlus` is not invoked and the error SnackBar is shown.
