# Lesson list tutor-session status cache is keyed by topicId but read by lesson id — status badges never show

## Severity
Medium — the in-progress/completed status feature is silently dead (no lesson ever shows a status icon/chip).

## Affected area
Lessons — `lib/features/lessons/presentation/lesson_list_screen.dart` (`_loadTutorSessionStatuses`, build's `itemBuilder`).

## Description
`_loadTutorSessionStatuses` (lines 69-87) populates `_statusCache` keyed by the session's **topic** id:
```dart
for (final session in sessions) {
  final lessonId = session.topicId ?? '';      // :76 — actually a TOPIC id
  if (session.completed) {
    _statusCache[lessonId] = LessonStatusDisplay.completed;
  } else if (session.type == SessionType.tutoring && !session.completed && session.endTime == null) {
    _statusCache[lessonId] = LessonStatusDisplay.inProgress;
  }
}
```
but the list reads the cache with each lesson's own **lesson** id:
```dart
final l = _lessons[index];
final status = _statusCache[l.id];             // :171 — LESSON id
```
A lesson's `id` never equals a session's `topicId`, so `_statusCache[l.id]` always returns `null`. Every `LessonListItem` therefore receives `status: null` and never renders the in-progress/completed indicator — the whole status-badge feature is dead. The `Session` model exposes `lessonIds` (`lib/core/data/models/session_model.dart:108`), so the cache should be populated per lesson id.

## Steps to reproduce
1. Complete (or start) a tutoring session for a topic that has lessons.
2. Open the lesson list for that topic (`LessonListScreen`).
3. Observe that no lesson shows an in-progress/completed status icon or chip.

**Expected vs Actual**

- **Expected:** lessons covered by a completed/in-progress tutoring session show the corresponding status badge.
- **Actual:** no lesson ever shows a status (the cache keys never match the lookup keys).

## Code analysis
- `lib/features/lessons/presentation/lesson_list_screen.dart:76` — `final lessonId = session.topicId ?? '';` (misnamed; it is a topic id, used as the cache key).
- `lib/features/lessons/presentation/lesson_list_screen.dart:78,80` — `_statusCache[lessonId] = ...` writes under a topic id.
- `lib/features/lessons/presentation/lesson_list_screen.dart:171` — `final status = _statusCache[l.id];` reads under a lesson id → always `null`.
- `lib/core/data/models/session_model.dart:108` — `Session.lessonIds` (`List<String>`) is the correct per-lesson key source.

## Suggested approach
Populate the cache per lesson id by iterating `session.lessonIds`:
```dart
final status = session.completed
    ? LessonStatusDisplay.completed
    : (session.type == SessionType.tutoring && session.endTime == null
        ? LessonStatusDisplay.inProgress
        : null);
if (status != null) {
  for (final lessonId in session.lessonIds) {
    _statusCache[lessonId] = status;
  }
}
```
(If the intent is per-topic rather than per-lesson, key by `topicId` and read with `l.topicId` instead — but the current topic-key/lesson-read mismatch must be resolved either way.) Add a widget/unit test with a session carrying `lessonIds` and assert the matching `LessonListItem` receives a non-null `status`.
