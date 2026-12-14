# `throw Exception(result.error)` inside `Result.capture` (session + exam paths)

Status: claimed by sk-fixer-5h at 2026-12-13T23:36:32Z
## Severity
Critical — the exact anti-pattern named in AGENTS.md ("Public repository and service method return types must be Result<T>; throw only in private helpers").

## Audit source
Read-only code audit, error handling (Dec 2026). (Sibling instances in `lesson_feedback_repository` and `progress_export_service` were already fixed on master in commit `77dfc497`; these two remain.)

## Affected area
`lib/core/data/repositories/session_repository.dart:123`, `lib/features/practice/services/exam_session_service.dart:398,404`.

## Description
```dart
// session_repository.dart:123, inside return Result.capture(() async { ... }, context: 'getTodayDurationBySubject');
if (todayResult.isFailure) throw Exception(todayResult.error);
```
```dart
// exam_session_service.dart:398,404, inside Result.capture(..., context: 'ExamSessionService.finishExam');
throw Exception(saveResult.error ?? 'Failed to save exam session');
throw Exception(examSaveResult.error ?? 'Failed to save exam result');
```

Each converts a typed `Result.failure` back into an exception only so the outer `capture` can stringify it into `Failure("Exception: ...")`. This loses the original error, double-wraps the message, defeats `Result`-based control flow, and makes the `context:` log misleading (reported as a thrown exception rather than the domain error). Sibling methods in the same files (`getTodayDurationMs:111`, `getTodaySessionCount:174`) already show the correct pattern: early `return Result.failure(...)`.

## How to resolve
1. `session_repository.dart:123` → `return Result.failure(todayResult.error);` (or restructure to call `getByDate` outside the `capture` block like `getTodayStats` does).
2. `exam_session_service.dart:398,404` → `return Result.failure(saveResult.error ?? 'Failed to save exam session');` (same for the exam-save line); keep the `_logger.w` lines already above them.
3. Add/extend unit tests asserting the returned `Result` is a clean failure (no `"Exception: "` prefix) when the inner repo call fails.

## Acceptance criteria
- [ ] No `throw` inside `Result.capture` in either file (grep `throw Exception` in both returns nothing).
- [ ] Failure-path tests pass: `session_repository` tests + `exam_session_service_test.dart`.
- [ ] `flutter analyze` clean on both files.

## Related findings
`idle-executor-runprep-throws-instead-of-result`, `repository-typeerror-catch-masks-bugs`. (Fixed siblings: commit `77dfc497` — `lesson_feedback_repository.submitFeedback`, `progress_export shareComprehensiveCSV/PDF`, mentor chat-stream log.)
