# Session history export shows "exported" success even when the write fails
Status: claimed by opencode-agent at 2026-10-11T18:38:11Z

## Severity
Low-Medium — false success feedback; user believes the export happened when no share sheet ever opened

## Affected area
Sessions — `lib/features/sessions/services/session_export_service.dart` (`shareCSV`/`shareJSON`/`sharePDF`); consumer: `lib/features/sessions/presentation/session_history_screen.dart` (`_handleExport`)

## Description
The `shareCSV`/`shareJSON`/`sharePDF` methods return `Future<void>` and **silently no-op** when the underlying file write fails:

```dart
final result = await writeCSVFile(sessions, filename);
if (result.isSuccess) {
  await SharePlus.instance.share(...);
}
// ← failure path: nothing happens, no error reported
```

`writeCSVFile`/`writeJSONFile`/`writePDFFile` return `Result.failure(...)` when e.g. `getTemporaryDirectory()` throws (storage permission denied) or the file write fails. Because `shareCSV` swallows that failure, `_handleExport` proceeds to show the success SnackBar unconditionally:

```dart
await SessionExportService.shareCSV(sessions, filename, l10n: l10n);
if (mounted) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.sessionHistoryExportedCsv)),
  );
}
```

(The web branch is unaffected — it shares from memory. The comprehensive exports via `ProgressExportService` already return `Result` and their share methods `throw` on failure, which the `catch` in `_handleExport` turns into the error SnackBar — only the three session-history share methods are broken.)

## Steps to reproduce
1. Deny storage/temporary-directory access (or otherwise make `getTemporaryDirectory()` throw) on Android/iOS.
2. Open Session history with at least one session, tap the share icon, choose CSV/JSON/PDF.
3. Observe the UI.

**Expected vs Actual**

- **Expected:** no share sheet opens and an error SnackBar (`exportFailed`) is shown.
- **Actual:** no share sheet opens, but a success SnackBar ("Session history exported") is shown.

## Code analysis
- `lib/features/sessions/services/session_export_service.dart:257-280` (`shareCSV`), `282-309` (`shareJSON`), `311-342` (`sharePDF`) — `Future<void>` return; `if (result.isSuccess)` guard drops failures on the floor.
- `lib/features/sessions/services/session_export_service.dart:194-255` — `writeCSVFile` (194), `writeJSONFile` (215), `writePDFFile` (236) return `Result.failure` (e.g. `getTemporaryDirectory()` throwing is caught at lines 245-254).
- `lib/features/sessions/presentation/session_history_screen.dart:123-146` — success SnackBar shown unconditionally after each `await share…` call.

## Suggested approach
Change the three share methods to return `Future<Result<void>>` (propagating the write `Result`, and wrapping `SharePlus.instance.share` in try/catch), and in `_handleExport` branch on the result: show the success SnackBar only on success and the existing `exportFailed` SnackBar on failure. Add a unit test with a failing `writeCSVFile` (e.g. injected temp-dir failure) asserting the caller receives a failure.
