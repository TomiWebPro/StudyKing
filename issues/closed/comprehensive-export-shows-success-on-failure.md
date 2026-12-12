# Comprehensive export shows success SnackBar even when the export/share fails
Status: claimed by fixer-agent at 2026-10-13T22:12:26Z
## Severity
Medium — user is told the export succeeded when nothing was shared

## Affected area
`lib/features/sessions/presentation/session_history_screen.dart` (`_handleExport`,
`:188-203`); root cause `lib/core/services/progress_export_service.dart`
(`shareComprehensiveCSV/JSON/PDF`)

## Description
`ProgressExportService.shareComprehensiveCSV/JSON/PDF` return
`Future<Result<void>>` and wrap their whole body in `Result.capture(...)`, which
converts any thrown exception into `Result.failure` (it never rethrows).
`_handleExport` awaits these calls (`:193-202`) but never checks
`isSuccess`/`isFailure` and unconditionally shows
`l10n.comprehensiveReportExported`. The outer `catch` at `:206` never fires for
these branches because the methods do not throw.

This contradicts the intent recorded in closed issue
`session-export-shows-success-when-write-fails`, whose fix note claims the
comprehensive share methods "throw on failure, which the catch in `_handleExport`
turns into the error SnackBar" — true for the three session-history share
methods (fixed there), but false for the comprehensive ones.

## Steps to reproduce
1. Open Session History → export → "Comprehensive CSV/PDF/JSON".
2. Make the share fail (e.g. `SharePlus.instance.share` throws on an
   unsupported platform, or `exportComprehensiveCSV` fails internally).

**Expected vs Actual**

- **Expected:** `l10n.exportFailed(...)` SnackBar, like the working
  `csv`/`pdf`/`json` branches (`:127-164`) which branch on `isSuccess`.
- **Actual:** `l10n.comprehensiveReportExported` success SnackBar.

## Code analysis
- `lib/core/services/progress_export_service.dart:406-495` — the three share
  methods return `Result.capture(...)`; failures become `Result.failure`.
- `lib/features/sessions/presentation/session_history_screen.dart:193-202` —
  results awaited but ignored; success SnackBar shown unconditionally.

## Suggested approach
Capture each result and branch on it, e.g.
`final result = await exportService.shareComprehensiveCSV(...); if (result.isFailure) throw ...`
or show the failure SnackBar directly, mirroring the `csv`/`pdf`/`json`
branches.
