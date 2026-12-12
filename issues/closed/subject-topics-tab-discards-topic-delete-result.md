# SubjectTopicsTab discards topic delete Results — failed topic delete shows "Deleted" snackbar

Status: claimed by opencode-agent at 2026-10-13T18:45:14Z
## Severity
Medium — the topic delete handler awaits `topicRepo.delete(topic.id)` and `subjectRepoResult.removeTopicFromSubject(...)` discarding both Results. The repositories catch internally and return `Result.failure` (never throw), so a failed delete still updates dependencies, reloads, and shows the success SnackBar (`l10n.topicDeleted`); the topic reappears on the next load. (The closed `subject-topics-tab-discards-topic-create-result` issue covered only the create path; the delete path still discards.)

## Affected area
Subjects — `lib/features/subjects/presentation/widgets/subject_topics_tab.dart` (delete handler, lines 255 and 273).

## Description
```dart
try {
  final topicRepo = ref.read(topicRepositoryProvider);
  await topicRepo.delete(topic.id);            // line 255 — Result discarded
  ...
  final subjectRepoResult = await ref.read(subjectsRepositoryProvider.future);
  await subjectRepoResult.removeTopicFromSubject(widget.subjectId, topic.id);  // line 273 — discarded

  await _loadTopics();
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.topicDeleted)),   // success shown unconditionally
    );
  }
} catch (e) { /* only fires for thrown exceptions, not write failures */ }
```

## Steps to reproduce
1. Open a subject's Topics tab with at least one topic.
2. Make the topics box unwritable.
3. Delete a topic and confirm.
4. Observe: the topic is removed from the on-screen list and a "topic deleted" SnackBar appears, but the topic is still in Hive and reappears on reload.

**Expected vs Actual**

- **Expected:** check both Results; on failure log and show `l10n.topicDeleteFailed(l10n.somethingWentWrong)` without removing the topic locally.
- **Actual:** delete failures are masked as success.

## Code analysis
- `lib/features/subjects/presentation/widgets/subject_topics_tab.dart:255` — `await topicRepo.delete(topic.id);` result discarded.
- `lib/features/subjects/presentation/widgets/subject_topics_tab.dart:273` — `await subjectRepoResult.removeTopicFromSubject(...)` result discarded.
- `lib/core/data/repository.dart:97-105` — `delete` returns `Result.failure` without throwing.

## Suggested approach
Capture and check both results and route failures to the existing `topicDeleteFailed` SnackBar:

```dart
final deleteResult = await topicRepo.delete(topic.id);
if (deleteResult.isFailure) {
  _logger.w('Delete topic failed', deleteResult.error);
  if (mounted) { /* show topicDeleteFailed snackbar */ }
  return;
}
```
