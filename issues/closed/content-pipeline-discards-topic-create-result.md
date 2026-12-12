# ContentPipeline discards TopicRepository.create()'s Result — phantom topicId persisted on sources and subjects

Status: claimed by ling-fix-agent at 2026-10-13T19:31:56Z
## Severity
Medium-high — when topic auto-creation fails (topics box not open / disk full), the pipeline still links the never-created topic id to the subject and returns it as the classified topic, so the source is saved with a `topicId` that does not exist in the topics box. Every question later generated under that source references the phantom topic; the subject's `topicIds` list contains a dangling id. Silent data corruption, same defect class as the fixed `content-pipeline-discards-source-save-results` (which covered only `_sourceRepository` saves).

## Affected area
Ingestion — `lib/features/ingestion/services/content_pipeline.dart`:
- `_resolveClassifiedTopic` (line 581; discarded create at line 611; called from `processFullPipeline` line 288)
- `_classifyTopic` (line 708; discarded create at line 752; called from `processFullPipeline` line 295)
- `_extractTopicsFromSyllabus` (line 770; discarded create at line 826; called from `processFullPipeline` line 314)

## Description
`TopicRepository.create` → `Repository.put` (`lib/core/data/repository.dart:67-75`) catches every exception internally and returns `Result.failure` — it never throws. All three helpers await the create discarding the Result, then unconditionally:

```dart
await _topicRepository.create(newTopic);          // line 611 / 752 / 826 — Result discarded
final subjRepo = SubjectRepository();
await subjRepo.init();
await subjRepo.addTopicToSubject(subjectId, newTopic.id);   // links a topic that was never written
_logger.i('Auto-created topic ...');
return newTopic.id;                              // caller persists this phantom id on the source
```

The surrounding `catch (e)` blocks are dead code for write failures (nothing throws), so a failed create is silently converted into a valid-looking topic id. In `processFullPipeline`:

- chunked classification (line 288): `matchedTopicId` = phantom id → `updated.copyWith(topicId: matchedTopicId)` is saved (line 304-305);
- single-chunk classification (line 295): same via `_classifyTopic`;
- syllabus upload (line 314): `_extractTopicsFromSyllabus` returns a list of phantom ids (create failures are not skipped, so `createdIds` contains ids that were never persisted) and the source's `topicId` is set to `extractedTopicIds.first`.

## Steps to reproduce
1. Make the topics Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. Upload content whose classified topic is not in the existing topics list (so the auto-create branch runs), with a non-empty `subjectId`.
3. Observe: `processFullPipeline` returns `Result.success` and the source (and its subject link) reference a topic id that does not exist in the topics box; questions generated from the source inherit the dangling `topicId`.

**Expected vs Actual**

- **Expected:** each create `Result` is checked; on failure the error is logged (`_logger.w`) and the helper returns `''` (or skips that topic), so the source keeps its previous/empty `topicId` and no dangling subject link is written.
- **Actual:** create failures are silent; phantom topic ids are returned, linked to the subject, and persisted on the source.

## Code analysis
- `lib/features/ingestion/services/content_pipeline.dart:611` — `await _topicRepository.create(newTopic);` in `_resolveClassifiedTopic`, Result discarded; `return newTopic.id;` at line 616.
- `lib/features/ingestion/services/content_pipeline.dart:752` — same in `_classifyTopic`; `return newTopic.id;` at line 757.
- `lib/features/ingestion/services/content_pipeline.dart:826` — same in `_extractTopicsFromSyllabus` loop; `createdIds.add(topic.id)` at line 828 regardless of the write outcome.
- `lib/features/ingestion/services/content_pipeline.dart:303-309` — caller persists the returned (possibly phantom) id on the source.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
Capture and branch on each create `Result`: on failure, log with `_logger.w('...', result.error)` and `return ''` in `_resolveClassifiedTopic`/`_classifyTopic` (before the `SubjectRepository` link), and `continue` in `_extractTopicsFromSyllabus` (skipping both the subject link and `createdIds.add`). Add hand-written-fake tests where `TopicRepository.create` returns `Result.failure`, asserting `processFullPipeline` leaves `source.topicId` empty instead of a non-existent id (needs `Hive.init` + `SubjectAdapter`/`TopicAdapter` registered so the inline `SubjectRepository().init()` succeeds and the buggy path would otherwise return the phantom id).
