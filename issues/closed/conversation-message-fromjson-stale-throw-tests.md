# ConversationMessage.fromJson Stale Throw-Tests Leave Suite Red
Status: claimed by opencode-issue-fixer at 2026-10-13T12:35:22Z
**Severity:** major (blocks the `flutter test` gate for every run)
**Affected area:** Testing — ConversationMessage model coverage
**Reported by:** sk-fixer inline finder pass (full `flutter test`: 12445 passed, 2 failed)

## Description
Commit c2cdbf1 ("fix: fallback for unknown role/type in
ConversationMessage.fromJson") changed `ConversationMessage.fromJson`
to fall back (`MessageRole.student` / `MessageType.text`) instead of
throwing `StateError` on unknown role/type values (crash-proofing the
backup-restore path), and added regression tests in the placement-table
file `test/features/teaching/data/models/conversation_message_model_test.dart`.
It missed the duplicate-coverage file
`test/features/mentor/data/models/chat_message_data_test.dart`, which
still asserts the OLD pre-fix contract (`fromJson` throws on unknown
role/type). Those two tests now fail, so the suite is red on a clean
checkout.

## Steps to reproduce
1. Run `flutter test test/features/mentor/data/models/chat_message_data_test.dart`
   (or the full suite).
2. Two tests fail:
   - "ConversationMessage JSON serialization fromJson throws on unknown role"
   - "ConversationMessage JSON serialization fromJson throws on unknown type"

## Expected behavior
`flutter test` is green. The two tests assert the intended post-fix
contract: an unknown `role` string falls back to `MessageRole.student`
and an unknown `type` string falls back to `MessageType.text`, without
throwing — exactly the behavior covered by the regression tests added
in c2cdbf1.

## Actual behavior
`flutter test`: `05:27 +12445 -2: Some tests failed.` The suite is red
because the tests encode the obsolete throwing behavior that c2cdbf1
deliberately removed.

## Code analysis
- `test/features/mentor/data/models/chat_message_data_test.dart:363-398`
  — two tests expect `throwsA(isA<StateError>())` from `fromJson`.
- `lib/features/teaching/data/models/conversation_message_model.dart:145-153`
  — `fromJson` now uses `firstWhere(..., orElse: () => MessageRole.student)`
  and `orElse: () => MessageType.text` (c2cdbf1).
- `test/features/teaching/data/models/conversation_message_model_test.dart:104-136`
  — regression tests for the new fallback behavior (added by c2cdbf1).

## Suggested approach
Update the two stale tests in `chat_message_data_test.dart` to assert
the fallback contract (role `'alien'` → `MessageRole.student`; type
`'unknown_type'` → `MessageType.text`; no exception), mirroring the
regression tests in `conversation_message_model_test.dart`. No `lib/`
change is needed — the model fix is already correct and covered; only
the duplicate-coverage test file is stale.
