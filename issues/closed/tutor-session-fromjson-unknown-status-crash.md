# TutorSession.fromJson crashes on unknown status enum value
Status: claimed by sk-fixer-inline at 2026-10-13T12:18:04Z
**Severity:** major
**Affected area:** Teaching — TutorSession model (backup/restore path)
**Reported by:** codebase audit (finder pass)

## Description

`TutorSession.fromJson` deserializes the `status` field with
`SessionStatus.values.firstWhere((s) => s.name == json['status'])`
**without `orElse`**. When a backup (or any JSON source) contains a
status string that is not a current `SessionStatus` name — e.g. a value
added by a newer app version, or a corrupted/hand-edited backup —
`firstWhere` throws `StateError: Bad state: No element`, crashing the
entire backup-restore flow in `SettingsScreen`
(settings_screen.dart:1592) instead of degrading gracefully.

Every other model deserialized on the same restore switch (`Source`,
`Session`, `FocusSession`, `LlmTask`, `SettingsBox`, `LessonBlock`, …)
already uses `orElse` with a sensible default; this `firstWhere` is the
outlier.

## Steps to reproduce

1. Export a backup, then edit (or produce via newer app version) a
   `tutorSessions` entry with `"status": "paused"` (not a
   `SessionStatus` name).
2. Restore the backup in Settings → Backup.
3. Observe: restore aborts with an uncaught `StateError`
   ("Bad state: No element") instead of importing the remaining data.

Repro in a unit test:

```dart
TutorSession.fromJson({
  'id': 't1', 'studentId': 'st1', 'subjectId': 'subj1',
  'topicId': 'tp1', 'topicTitle': 'T',
  'status': 'paused',
  'startTime': DateTime(2026, 1, 1).toIso8601String(),
}); // throws StateError
```

## Expected behavior

Unknown status values fall back to a safe default
(`SessionStatus.planned`), matching the convention used by every other
model in the restore path, so one bad entry can never crash the whole
restore.

## Actual behavior

`StateError: Bad state: No element` propagates out of `fromJson`.

## Code analysis

- `lib/features/teaching/data/models/tutor_session_model.dart:162` —
  `SessionStatus.values.firstWhere((s) => s.name == json['status'])`
  without `orElse`.
- `lib/features/settings/presentation/settings_screen.dart:1592` —
  `TutorSession.fromJson(json)` invoked while restoring the
  `tutorSessions` Hive box from backup.
- Convention contrast: `lib/core/data/models/session_model.dart:177,191`,
  `lib/features/focus_mode/data/models/focus_session_model.dart:58` use
  `orElse`.

## Suggested approach

Add `orElse: () => SessionStatus.planned` to the `firstWhere` call;
add regression tests in
`test/features/teaching/data/models/tutor_session_model_test.dart`
covering an unknown status value.
