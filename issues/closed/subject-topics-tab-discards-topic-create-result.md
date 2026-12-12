# `SubjectTopicsTab` discards `TopicRepository.create()`'s `Result` — topic create/update/reorder failures masked as success
Status: claimed by issue-fixer at 2026-10-11T19:15:35Z

## Severity
Medium — "Topic created"/"Topic updated" SnackBars are shown and downstream writes (`addTopicToSubject`) run even when the topic was never persisted; topic reorder silently fails with a dead `catch`.

## Affected area
Subjects — `lib/features/subjects/presentation/widgets/subject_topics_tab.dart` (`_addTopic` line 81, `_editTopic` line 117, `_saveTopicOrder` line 282).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. `TopicRepository.create` returns `Future<Result<void>>` (`lib/core/data/repositories/topic_repository.dart:22-24`) and `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure` — it never throws. Three call sites discard the result:

1. `_addTopic` (line 81): `await topicRepo.create(result);` — on failure execution continues: `addTopicToSubject(widget.subjectId, result.id)` is still called with the unsaved topic's id, `_loadTopics()` reloads (topic absent), and a `l10n.topicCreated(result.title)` SnackBar is shown.
2. `_editTopic` (line 117): same discard — `l10n.topicUpdated(result.title)` SnackBar shown regardless of whether the update persisted; the `catch` (lines 123-131) is dead code for Hive failures.
3. `_saveTopicOrder` (line 282): `await topicRepo.create(updated);` inside `try/catch` (lines 278-287) — since `create` returns `Result.failure` instead of throwing, the `catch` never fires for write failures; a failed reorder is silently lost while the UI keeps the new order (`setState` at lines 270-274).

## Steps to reproduce
1. Make the topics Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. In a subject's Topics tab, add a topic (`_addTopic`): observe the "Topic created" SnackBar, but the topic is missing after reload and the subject-topic link points at a non-existent id.
3. Edit a topic (`_editTopic`): observe the "Topic updated" SnackBar, but the old title persists after reload.
4. Reorder topics (`_saveTopicOrder`): the list shows the new order, but the order is not persisted (reverts after reload) with no error shown.

**Expected vs Actual**

- **Expected:** each `create` `Result` is checked; on failure the error is logged (`_logger.w`) and the failure SnackBar (`l10n.topicUpdateFailed`/`somethingWentWrong`) is shown, leaving `_topics`/Hive untouched.
- **Actual:** failures are silent or masked as success; the UI mutates and reports the opposite of what happened.

## Code analysis
- `lib/features/subjects/presentation/widgets/subject_topics_tab.dart:81` — `await topicRepo.create(result);` in `_addTopic`, result discarded; success path continues unconditionally.
- `lib/features/subjects/presentation/widgets/subject_topics_tab.dart:84-95` — `addTopicToSubject`, `_loadTopics()`, and `l10n.topicCreated(...)` SnackBar run even on failure.
- `lib/features/subjects/presentation/widgets/subject_topics_tab.dart:117` — `await topicRepo.create(result);` in `_editTopic`, result discarded; `l10n.topicUpdated(...)` SnackBar shown regardless.
- `lib/features/subjects/presentation/widgets/subject_topics_tab.dart:282` — `await topicRepo.create(updated);` in `_saveTopicOrder`, result discarded; `catch` at line 284 is unreachable for repository write failures.
- `lib/core/data/repositories/topic_repository.dart:22-24` — `create` returns `Future<Result<void>>`.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
Check each `create` `Result`: on `isFailure`, log with `_logger.w` and show the failure SnackBar (and skip `addTopicToSubject` in `_addTopic`); in `_saveTopicOrder`, collect failures and surface at least a warning SnackBar when the order could not be persisted.
