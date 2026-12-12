# Content library "also delete questions" discards every question `delete()` Result — source deleted while questions survive
Status: claimed by opencode-agent at 2026-10-13T09:15:38Z
**Severity:** medium
**Affected area:** Ingestion — `lib/features/ingestion/presentation/content_library_screen.dart` (`_deleteSource`)
**Reported by:** finder pass (sk-finder rules)

## Description

AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. When the user confirms source deletion with "also delete questions", the code loops over `source.generatedQuestionIds` and awaits `_questionRepo.delete(qId)` **discarding every `Future<Result<void>>`**, then deletes the source regardless (lines 213-219):

```dart
if (alsoDeleteQuestions) {
  for (final qId in source.generatedQuestionIds) {
    await _questionRepo.delete(qId);   // line 215 — Result discarded
  }
}

final result = await _sourceRepo.delete(source.id);  // runs regardless
```

`QuestionRepository.delete` returns `Result.failure` (never throws) when the questions box is unwritable (`lib/core/data/repository.dart:97-105`). So if the questions box is failing while the sources box is writable, the user asks for the questions to be deleted, the source is deleted and shows "Source deleted", but all the generated questions silently survive — orphaned in the question bank, detached from any source, with no error shown. Partial failures (some questions deleted, some not) are equally silent.

## Steps to reproduce

1. Open the content library with a source that has generated questions.
2. Make the questions Hive box unavailable/failing (sources box still writable).
3. Delete the source with "also delete questions" checked and confirm.
4. Observe: the source row disappears and "Source deleted" shows.
5. Open Question Bank: the generated questions are still there — the user's explicit delete request was silently dropped.

**Expected vs Actual**

- **Expected:** each question `delete()` `Result` is checked; failures are logged (`_logger.w`) and surfaced, and the user is told the questions could not be deleted (the source delete can still proceed, but not silently).
- **Actual:** question-delete failures are silent; the source is removed while its questions remain.

## Code analysis

- `lib/features/ingestion/presentation/content_library_screen.dart:213-217` — question-delete loop discards every `Future<Result<void>>`.
- `lib/features/ingestion/presentation/content_library_screen.dart:219` — `_sourceRepo.delete(source.id)` runs regardless of the question-delete outcomes.
- `lib/core/data/repository.dart:97-105` — `delete` returns `Result.failure` instead of throwing.

## Suggested approach

Check each question-delete `Result`, log failures with `_logger.w('Failed to delete question $qId', result.error)`, and surface a warning SnackBar (`l10n.somethingWentWrong`) when any question delete failed, before proceeding with the source delete.
