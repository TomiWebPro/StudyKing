# Inline-practice focus session saved with hardcoded 5-minute duration and topic IDs in `subjectIds`
Status: claimed by opencode-agent at 2026-10-12T11:01:58Z

**Severity:** minor
**Affected area:** Focus mode — `lib/features/focus_mode/presentation/focus_timer_screen.dart` (`_onInlinePracticeComplete`)
**Reported by:** codebase audit

## Description

When inline practice completes during a focus session, a `FocusSession` is created and persisted with two hardcoded/wrong values:

```dart
final focusSession = FocusSession(
  id: 'focus_${now.millisecondsSinceEpoch}',
  studentId: studentId,
  startTime: now.subtract(const Duration(minutes: 5)),
  endTime: now,
  durationMinutes: 5,
  ...
  subjectIds: topicIds,
  ...
);
...
await repo.save(focusSession);
```

- `startTime`/`durationMinutes` are hardcoded to "5 minutes ago" / `5`, regardless of how long the inline practice actually took.
- `subjectIds` receives `topicIds` (`perTopic.keys` — topic IDs), so the session's subject field contains topic IDs.

The saved record shows up in focus history/focus-stats (`DashboardService.getFocusStats`, `SessionRepository.getByDate`) with wrong duration and wrong subject association.

## Steps to reproduce

1. Start a focus session, run inline practice for several minutes, and let it complete.
2. Open focus history (or the dashboard "focus today" stats).
3. Inspect the saved inline-practice session.

**Expected vs Actual**

- **Expected:** `durationMinutes`/`startTime` reflect the actual inline-practice elapsed time, and `subjectIds` contains subject IDs (or is empty when unknown).
- **Actual:** every inline-practice session is recorded as exactly 5 minutes, and `subjectIds` holds topic IDs.

## Code analysis

- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1068-1081` — `FocusSession` construction with `startTime: now.subtract(const Duration(minutes: 5))` (line 1071), `durationMinutes: 5` (line 1073), `subjectIds: topicIds` (line 1077) where `topicIds = perTopic.keys.toList()` (line 1032).
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1083-1088` — the mis-filled session is persisted via `focusSessionRepository.save`.
- `lib/features/dashboard/services/dashboard_service.dart:102-119` — focus stats aggregate `actualDurationMs`/sessions by `SessionType.focus`, so the wrong duration propagates.

## Suggested approach

Track the inline-practice start time when `_inlinePracticeActive` is set and compute the real duration (`now.difference(inlinePracticeStart)`). Map `perTopic` topic IDs to their subject IDs (or leave `subjectIds` empty) instead of assigning topic IDs directly. Add a test asserting the saved session's duration matches the elapsed time and `subjectIds` contains no topic IDs.
