# SubjectSelectionScreen discards repo.create/put Results — failed subject save reported as success

Status: claimed by opencode-agent at 2026-10-13T17:36:53Z
## Severity
Medium-high — `_save` awaits `repo.create(subject)` and `repo.put(...)` discarding both `Future<Result<void>>`s. `SubjectRepository.create`/`put` catch internally and return `Result.failure` (never throw), so a failed save still falls through to the success UI: seed-topic dialog, editing confirmation, and navigation proceed as if the subject was saved. Seed topic ids from failed creates are also attached to the subject.

## Affected area
Subjects — `lib/features/subjects/presentation/subject_selection_screen.dart` (`_save`, lines 99 and 115); helper `lib/features/subjects/data/seed_topic_creator.dart` (lines 32, 46).

## Description
```dart
final repo = await ref.read(subjectsRepositoryProvider.future);
await repo.create(subject);          // line 99 — Result discarded
...
final createdTopicIds = await createSeedTopics(topicRepo, subject.id, seedEntry);
final updatedSubject = subject.copyWith(topicIds: createdTopicIds);
await repo.put(updatedSubject.id, updatedSubject);   // line 115 — Result discarded
```
`createSeedTopics` (`seed_topic_creator.dart:32,46`) likewise discards `topicRepo.create(...)` and appends every generated id to `createdTopicIds` even when the create failed, so the subject ends up referencing topics that were never persisted.

## Steps to reproduce
1. Open the subject selection screen in create mode with a seed entry selected.
2. Make the subjects/topics Hive box unwritable (box not open / disk full).
3. Save the subject.
4. Observe: the "topics created" dialog and success flow run, but the subject (and its topics) are not in the repository after reload.

**Expected vs Actual**

- **Expected:** check `createResult.isFailure` / `putResult.isFailure`, log with the error, show the error SnackBar (`l10n.somethingWentWrong`), and abort the success flow.
- **Actual:** the success path runs unconditionally; data loss is invisible until restart.

## Code analysis
- `lib/features/subjects/presentation/subject_selection_screen.dart:99` — `await repo.create(subject);` result discarded; success UI follows unconditionally.
- `lib/features/subjects/presentation/subject_selection_screen.dart:115` — `await repo.put(updatedSubject.id, updatedSubject);` result discarded.
- `lib/features/subjects/data/seed_topic_creator.dart:32,46` — `await topicRepo.create(...)` results discarded; failed ids still collected.
- `lib/core/data/repository.dart:63-75` — `save`/`put` return `Result.failure` without throwing, so the surrounding `catch` never fires for write failures.

## Suggested approach
Check each result and bail out on failure:

```dart
final createResult = await repo.create(subject);
if (createResult.isFailure) {
  _logger.w('Failed to save subject', createResult.error);
  if (mounted) { /* show error SnackBar */ }
  return;
}
```
Same for `repo.put(...)`, and `createSeedTopics` should stop collecting ids (or return a `Result`) when a create fails.
