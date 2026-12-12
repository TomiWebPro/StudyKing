# ContentPipeline discards QuestionRepository.delete()'s Result — stale questions survive regeneration

Status: claimed by opencode-ling at 2026-10-13T19:42:17Z
## Severity
Medium — when a source is re-ingested with question regeneration, the old questions are deleted before the new ones are generated. If the delete fails (questions box not open / disk full), the failure is silent: the stale questions remain linked to the source while the new questions are appended, so the source ends up with duplicate/outdated questions and no error is shown. Same defect class as the fixed `content-pipeline-discards-source-save-results` (which covered only `_sourceRepository` saves at lines 117/218/220/245/288/301/327/371/438/446/458, not this delete).

## Affected area
Ingestion — `lib/features/ingestion/services/content_pipeline.dart` (`processFullPipeline` question-generation stage, discarded delete at line 364; reached when `oldQuestionIds.isNotEmpty`).

## Description
In the question-generation stage, previously generated questions are removed before new ones are created:

```dart
if (oldQuestionIds.isNotEmpty) {
  for (final oldId in oldQuestionIds) {
    await _questionRepository.delete(oldId);   // line 364 — Result discarded
  }
}
```

`QuestionRepository` extends `Repository<Question>`, and `Repository.delete` (`lib/core/data/repository.dart:97-105`) catches every exception internally and returns `Result.failure` — it never throws. The Result is discarded with no `try/catch` and no `isFailure` check, so a failed delete is silently dropped. The pipeline then generates and links the new question ids, and the final "completed" save reports success — while the old questions are still in the box and still referenced by the source.

## Steps to reproduce
1. Ingest a source with questions (so `oldQuestionIds` is non-empty on re-ingestion).
2. Make the questions Hive box unavailable/failing (box not open, disk full) so `Repository.delete` returns `Result.failure`.
3. Re-ingest the same source with `generateQuestions: true` and the old question ids.
4. Observe: the pipeline reports success, but the old questions were never deleted — the source now references both the stale and the new questions (duplicates on reload).

**Expected vs Actual**

- **Expected:** each delete `Result` is checked; on failure the error is logged (`_logger.w`) and the pipeline fails (or skips regeneration), so the UI surfaces the ingestion error instead of silently keeping stale questions.
- **Actual:** delete failures are silent; stale questions survive regeneration while new ones are appended, and the pipeline returns success.

## Code analysis
- `lib/features/ingestion/services/content_pipeline.dart:362-366` — `await _questionRepository.delete(oldId);` in the regeneration loop, Result discarded (no `isFailure` check, no surrounding try/catch).
- `lib/features/ingestion/services/content_pipeline.dart:368+` — new question ids are generated and linked regardless of whether the old ones were removed.
- `lib/core/data/repository.dart:97-105` — `delete` returns `Result.failure` instead of throwing.

## Suggested approach
Capture and branch on each delete `Result`:
```dart
final deleteResult = await _questionRepository.delete(oldId);
if (deleteResult.isFailure) {
  _logger.w('Failed to delete stale question $oldId', deleteResult.error);
  return Result.failure(deleteResult.error);
}
```
Add hand-written-fake tests where `QuestionRepository.delete` returns `Result.failure`, asserting `processFullPipeline` propagates the failure instead of returning success with duplicated questions.
