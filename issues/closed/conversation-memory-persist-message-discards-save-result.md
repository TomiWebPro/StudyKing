# `ConversationMemory._persistMessage` discards `saveMessage`'s `Future<Result<void>>` — conversation persistence failures are silent
Status: claimed by issue-fixer at 2026-10-11T19:26:49Z

## Severity
Medium — a failed Hive write of a conversation message is dropped with no `Result`, no `await`, and no log; the in-memory history diverges from what is persisted, so messages shown in the UI will not survive an app restart and the failure leaves no trace.

## Affected area
Core services / teaching — `lib/core/services/conversation_memory.dart` (`_persistMessage`, called from `addMessage`, `_compressOldMessages`, `_dropOldestMessages`); dependency `lib/features/teaching/data/repositories/conversation_repository.dart:17-19` (`saveMessage`).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and *"Empty `catch` blocks are forbidden. Every catch must log the error."* `_persistMessage` (lines 165-169) is a fire-and-forget helper that calls `repo.saveMessage(msg)` **without awaiting it and discarding the returned `Future<Result<void>>`**:

```dart
void _persistMessage(ConversationMessage msg) {
  final repo = _repository;
  if (repo == null) return;
  repo.saveMessage(msg);   // line 168 — Future<Result<void>> dropped
}
```

`ConversationRepository.saveMessage` → `create` → `Repository.put` (`lib/core/data/repository.dart:67-75`) catches every exception internally and returns `Result.failure` — it **never throws**. Consequently:

1. The discarded future never completes with an error, so nothing is logged (violating the "every catch must log" spirit — here there is not even a catch, the failure is invisible).
2. `addMessage` (lines 53-81) returns `Result.success` because `Result.capture` only wraps the in-memory operations; persistence failure is indistinguishable from success.

`ConversationManager` (the production caller, `lib/features/teaching/services/conversation_manager.dart`) relies on `_memory.addUserMessage`/`addAssistantMessage` Results for persistence feedback (e.g. `:194`, `:215`, `:292`), but those Results can never reflect a Hive write failure because `_persistMessage` drops it. A student's tutor conversation or quick-guide history is shown in the UI but silently never written to disk.

Note the closed `conversation-memory-summarization-on-truncation.md` issue covered the summarization-on-truncation behavior; this is the distinct write-path issue — the persistence `Result` is discarded with no logging anywhere.

## Steps to reproduce
1. Make the `conversations` Hive box unwritable (box not open / disk full) so `Repository.put` returns `Result.failure`.
2. Send a message in the tutor (or quick guide) so `ConversationMemory.addMessage` runs.
3. Observe: `addMessage` returns success, the message renders in the UI, but `ConversationRepository.getSessionMessages` returns nothing for the session; no warning is logged.

**Expected vs Actual**

- **Expected:** `_persistMessage` awaits `saveMessage` and logs the failure with `_logger.w` (and ideally the `addMessage` `Result` reflects persistence outcome, or at minimum the failure is logged).
- **Actual:** the `Future<Result<void>>` is dropped; write failures are completely silent.

## Code analysis
- `lib/core/services/conversation_memory.dart:165-169` — `_persistMessage` is `void`, calls `repo.saveMessage(msg)` without `await`, discards the `Future<Result<void>>`.
- `lib/core/services/conversation_memory.dart:78` — `_persistMessage(msg)` invoked from `addMessage` (also `:108`, `:134`, `:149` from the compression/truncation paths).
- `lib/features/teaching/data/repositories/conversation_repository.dart:17-19` — `saveMessage` returns `Future<Result<void>>`.
- `lib/core/data/repository.dart:67-75` — `put` catches internally and returns `Result.failure` (never throws), so the dropped future can never surface the failure.
- `lib/features/teaching/services/conversation_manager.dart:194,215,292` — production callers check `addMessage`'s `Result`, which can never be a failure due to this discard.

## Suggested approach
Make persistence awaited and failure-logging explicit, e.g.:
```dart
Future<void> _persistMessage(ConversationMessage msg) async {
  final repo = _repository;
  if (repo == null) return;
  final result = await repo.saveMessage(msg);
  if (result.isFailure) {
    _logger.w('Failed to persist conversation message ${msg.id}', result.error);
  }
}
```
and `await _persistMessage(msg)` (or `unawaited(_persistMessage(msg)...)` with the log inside) from `addMessage`. Optionally propagate persistence failure into `addMessage`'s `Result`. Add a unit test with a fake `ConversationRepository` whose `saveMessage` returns `Result.failure`, asserting the failure is logged (and surfaced) rather than silently dropped.
