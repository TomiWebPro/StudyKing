# `setState` after `await` on a navigate-away screen; throwing lookups on UI paths

Status: claimed by sk-fixer-5h at 2026-12-13T23:38:09Z
## Severity
Major — the app invites the exact flows that crash it.

## Audit source
Read-only code audit, UI robustness (Dec 2026; `cancelJob` independently corroborated by the error-handling audit).

## Affected area
- `lib/features/ingestion/presentation/upload_screen.dart:256-293` (`_enqueueBulkFiles`; `mounted` guard only afterwards at L295; same hole in the `fillRequiredFields` path at L273). Comments at L661-676 and L1073-1076 state background-bulk uploads return immediately so "the student can freely navigate away".
- `lib/features/ingestion/services/bulk_ingestion_service.dart:553-557`, callers at `upload_screen.dart:1173-1180,1201-1204`:
  ```dart
  final job = _jobs.firstWhere((j) => j.id == jobId, orElse: () => throw StateError('Job not found: $jobId'));
  ```
- `lib/features/practice/presentation/screens/practice_screen.dart:550-553`: `weakQuestions.firstWhere((q) => q.id == orderedQuestionIds.first)` after `await scorer.scoreQuestions(...)` — if scoring filters/dedupes or the list changed between awaits, the predicate matches nothing → `StateError` ("No element"), caught generically, navigation aborts with a bare error snackbar.

## Description
1. Enqueue files → navigate away while `enqueueBulk` is in flight → `setState()` on a disposed `State` → exception. The screen's own copy advertises leaving mid-enqueue.
2. Job tiles render Cancel/Retry per job while the job list mutates (completion, auto-remove, another screen cancelling). Tapping a button for an already-removed job throws `StateError` on the UI event path → crash instead of no-op.
3. Stale ordered-question id post-await → `firstWhere` throws `StateError`, killing the weak-areas practice launch.

## How to resolve
1. Add `if (!mounted) return;` immediately after each `await` in `_enqueueBulkFiles` (both paths), before any `setState`.
2. `cancelJob`: return early when absent (`final i = _jobs.indexWhere(...); if (i == -1) { _logger.w(...); return; }`). Never `throw` across a UI callback boundary (or return `Result<void>`).
3. `practice_screen:550-553`: use `.firstWhereOrNull(...)` with an explicit graceful fallback, or carry the topic id alongside the scored pair instead of re-looking it up.
4. Tests: dispose-during-enqueue (pump, start enqueue, pop route, complete future → no exception), cancel unknown job id (no throw), weak-areas launch with filtered-out question (graceful fallback).

## Acceptance criteria
- [ ] Regression tests for all three pass; manual enqueue-and-leave + stale-cancel-button walkthroughs show no crash.
- [ ] Full `flutter test` passes.

## Related findings
`throw-in-ui-handlers-and-unsafe-null-asserts` (same `cancelJob` throw), `upload-screen-subject-dropdown-assert` (same screen).
