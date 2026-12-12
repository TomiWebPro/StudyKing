# ConversationMessage.fromJson crashes on unknown role/type enum values
Status: claimed by opencode-fixer at 2026-10-13T12:13:04Z
**Severity:** major
**Affected area:** Teaching — ConversationMessage model (backup/restore path)
**Reported by:** codebase audit (finder pass)

## Description

`ConversationMessage.fromJson` deserializes the `role` and `type`
fields with `MessageRole.values.firstWhere(...)` /
`MessageType.values.firstWhere(...)` **without `orElse`**. When a
backup (or any JSON source) contains a role/type string that is not a
current enum name — e.g. a value added by a newer app version, or a
corrupted/hand-edited backup — `firstWhere` throws
`StateError: Bad state: No element`, crashing the entire
backup-restore flow in `SettingsScreen` (settings_screen.dart:1590)
instead of degrading gracefully.

Every other model deserialized on the same restore switch
(`Source`, `Session`, `FocusSession`, `LlmTask`, `SettingsBox`,
`LessonBlock`, …) already uses `orElse` with a sensible default;
these two `firstWhere` calls are the outliers.

## Steps to reproduce

1. Export a backup, then edit (or produce via newer app version) a
   `conversations` entry with `"role": "assistant"` (not a
   `MessageRole` name) or `"type": "newKind"` (not a `MessageType` name).
2. Restore the backup in Settings → Backup.
3. Observe: restore aborts with an uncaught `StateError`
   ("Bad state: No element") instead of importing the remaining data.

Repro in a unit test:

```dart
ConversationMessage.fromJson({
  'id': 'm1', 'sessionId': 's1',
  'role': 'assistant', 'type': 'text',
  'content': 'hi', 'timestamp': DateTime(2026, 1, 1).toIso8601String(),
}); // throws StateError
```

## Expected behavior

Unknown enum values fall back to a safe default (e.g.
`MessageRole.student`, `MessageType.text`), matching the convention
used by every other model in the restore path, so one bad entry can
never crash the whole restore.

## Actual behavior

`StateError: Bad state: No element` propagates out of `fromJson`.

## Code analysis

- `lib/features/teaching/data/models/conversation_message_model.dart:135-136`
  — `MessageRole.values.firstWhere((r) => r.name == json['role'])` and
  `MessageType.values.firstWhere((t) => t.name == json['type'])`, both
  without `orElse`.
- `lib/features/settings/presentation/settings_screen.dart:1590` —
  `ConversationMessage.fromJson(json)` invoked while restoring the
  `conversations` Hive box from backup.
- Convention contrast: `lib/core/data/models/source_model.dart:101,135`,
  `lib/core/data/models/session_model.dart:177,191`,
  `lib/features/focus_mode/data/models/focus_session_model.dart:58` all
  use `orElse`.

## Suggested approach

Add `orElse: () => MessageRole.student` and
`orElse: () => MessageType.text` fallbacks to the two `firstWhere`
calls; add regression tests in
`test/features/teaching/data/models/conversation_message_model_test.dart`
covering unknown role/type values.
