# TutorService.startLesson discards `LessonRepository.create()`'s Result — lesson "starts" but the lesson record is never persisted
Status: claimed by opencode at 2026-10-13T08:55:03Z
**Severity:** medium
**Affected area:** Teaching — `lib/features/teaching/services/tutor_service.dart` (`startLesson`, line 215)
**Reported by:** finder pass (sk-finder rules)

## Description

AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. In `startLesson`, after generating the lesson plan the code persists the new lesson and immediately adopts it:

```dart
await _lessonRepository.create(lesson);   // line 215 — Future<Result<void>> discarded
_currentLessonId = lesson.id;             // line 216 — adopted regardless
_currentLessonBlocks = lesson.blocks;
```

`LessonRepository.create` (`lib/features/lessons/data/repositories/lesson_repository.dart:16`) returns `Future<Result<void>>` via `Repository.put` (`lib/core/data/repository.dart:67-75`), which catches internally and returns `Result.failure` — it never throws. So when the lessons box is unwritable, `create` returns `Result.failure`, execution continues, `_currentLessonId` points at a lesson that does not exist, and the `ConversationManager` is returned to the caller as if the lesson had started. The outer `catch`/`rethrow` only fires for thrown exceptions, so the failure is masked.

Downstream, `_updateLessonRecordAfterSession` (line 395) does `get(_currentLessonId!)`, which returns no data for the unpersisted id, so the session-completion notes block is silently skipped too — the entire lesson record (blocks + session notes) is lost with no error surfaced.

## Steps to reproduce

1. Make the lessons Hive box unavailable/failing (sources box still writable).
2. Start a tutoring session on a topic.
3. Observe: `startLesson` returns a manager normally (no error), the session runs, but `LessonRepository.get` for the assigned `_currentLessonId` finds nothing — no lesson record exists.
4. Complete the session: the "Session completed" notes block is never written (the `get` returns no data).

**Expected vs Actual**

- **Expected:** the `create` `Result` is checked; on failure the error is logged and propagated (roll back the session start like the exception path via `_rollbackFailedLessonStart`, or return the failure to the caller).
- **Actual:** a failed lesson write is indistinguishable from success; the lesson and its session notes are silently lost.

## Code analysis

- `lib/features/teaching/services/tutor_service.dart:215` — `await _lessonRepository.create(lesson);` result discarded.
- `lib/features/teaching/services/tutor_service.dart:216-219` — `_currentLessonId`/`_currentLessonBlocks`/`_currentManager` adopted unconditionally.
- `lib/features/teaching/services/tutor_service.dart:221-224` — `catch`/`rethrow` only covers thrown exceptions; `Repository.put` failures bypass it.
- `lib/features/teaching/services/tutor_service.dart:395-396` — `_updateLessonRecordAfterSession` silently no-ops when the lesson was never persisted.
- `lib/features/lessons/data/repositories/lesson_repository.dart:16` — `create` returns `Future<Result<void>>`.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach

```dart
final createResult = await _lessonRepository.create(lesson);
if (createResult.isFailure) {
  _logger.w('Failed to persist lesson ${lesson.id}', createResult.error);
  final error = StateError(createResult.error ?? 'Failed to create lesson');
  await _rollbackFailedLessonStart(session, scheduledSessionId, error);
  return Future.error(error);
}
_currentLessonId = lesson.id;
```
