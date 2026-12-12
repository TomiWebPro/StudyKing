# Session Hive adapter silently drops `status`, `lessonReady`, and `tutorSessionId`

Status: claimed by opencode-agent at 2026-10-14T04:23:40Z
**Severity:** high
**Affected area:** Sessions — `lib/features/sessions/data/adapters/session_adapter.dart`
**Reported by:** inline finder pass (sk-finder rules)

## Description

`SessionAdapter.write()` declares `writeByte(18)` and writes field
indices 0–17 only. The `Session` model additionally declares
`lessonReady` (default `true`), `tutorSessionId` (default `null`),
and `status` (default `SessionStatus.planned`) — none of which the
adapter writes or reads. Every `Session` saved to the
`sessions_typed` Hive box therefore loses these three fields on
write, and any previously stored value is gone after the next app
start.

## Steps to reproduce

1. Start a tutoring lesson (`TutorService.startLesson` sets
   `status: SessionStatus.inProgress`, later `completed`; also
   sets `tutorSessionId`).
2. Complete/cancel the session (e.g. `focus_practice_service.dart`
   writes `status: SessionStatus.completed`; `main.dart` /
   `engagement_scheduler.dart` write `SessionStatus.cancelled`).
3. Restart the app and read the sessions box
   (`SessionRepository.getAll()` / `getScheduledLessons()`).

## Expected behavior

`status`, `lessonReady`, and `tutorSessionId` round-trip through
Hive like the other fields; `getScheduledLessons()` (which filters
`s.status == SessionStatus.planned`) returns only genuinely
planned sessions.

## Actual behavior

Every reloaded session reads back as `SessionStatus.planned`,
`lessonReady: true`, `tutorSessionId: null`. Consequences:

- `SessionRepository.getScheduledLessons()` (session_repository.dart:142-150)
  returns **completed and cancelled sessions as scheduled lessons**
  after every restart.
- The tutor-session link set at `tutor_service.dart:392`
  (`tutorSessionId: session.id`) is lost on reload.
- The planner's per-session lesson-ready flag
  (`planner_service.dart:550-552` `copyWith(lessonReady: …)`)
  reverts to the default `true`.

## Code analysis

- `lib/features/sessions/data/adapters/session_adapter.dart:77` —
  `writer.writeByte(18)` field count.
- `session_adapter.dart:15-46` — `read()` constructs `Session` from
  `fields[0]`..`fields[17]` only.
- `session_adapter.dart:76-116` — `write()` writes indices 0..17 only.
- `lib/core/data/models/session_model.dart:109-113,132,135-136` —
  the three unpersisted fields and their defaults.
- Live writers of the dropped fields: `tutor_service.dart:141,152,
  255,262,389,392,719,728`; `focus_practice_service.dart:178`;
  `conversation_manager.dart:534`; `main.dart:634`;
  `engagement_scheduler.dart:497`; `planner_service.dart:550-552`.
- The existing round-trip test never sets these fields, which is why
  the gap is untested.

## Suggested approach

Extend the adapter to field indices 18 (`lessonReady`), 19
(`tutorSessionId`), 20 (`status`), bump the field-count byte to 21,
and read them in `read()` with null-safe defaults so older 18-field
records still load (`fields[18] as bool? ?? true`,
`fields[19] as String?`, guarded enum lookup defaulting to
`SessionStatus.planned`). Add a round-trip regression test in
`test/features/sessions/data/adapters/session_adapter_test.dart`
asserting all three fields survive, plus a backward-compat test that
reads an 18-field record.
