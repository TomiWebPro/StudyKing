# ConversationMemory generates colliding message ids within the same millisecond

Status: claimed by opencode-agent at 2026-10-14T05:37:27Z
**Severity:** medium
**Affected area:** Core — `lib/core/services/conversation_memory.dart`, `lib/features/dashboard/data/repositories/conversation_repository.dart`
**Reported by:** inline finder pass (sk-finder rules)

## Description

`ConversationMemory.addMessage()` (and the assistant-message helpers)
assign ids as `'${sessionId ?? 'mem'}_${DateTime.now().millisecondsSinceEpoch}'`
(`conversation_memory.dart:61`, also used at `:98`, `:125`, `:141`).
Messages are persisted via `_persistMessage` →
`ConversationRepository.saveMessage` → `create` → Hive `put(message.id,
message)` (`conversation_repository.dart:13-14`), and Hive `put` with
an existing key **overwrites** the previous value.

Two messages added within the same millisecond therefore produce
identical ids, and the earlier message is silently lost from
persistence (the in-memory list keeps both until reload, so
`loadFromRepository()` shows a shorter history than what was
displayed).

## Steps to reproduce

1. Call `addAssistantMessage` twice in quick succession (streaming
   flows call it per chunk — `conversation_manager.dart:292,346`,
   `mentor_service.dart:231`; `mentor_schedule_handler.dart:91,125,144`
   calls it three times sequentially) so both land in the same
   millisecond (any fake/fast LLM chunk, or a tight loop in tests).
2. Reload from the repository (`loadFromRepository()`).

**Expected vs Actual**

- **Expected:** both messages persist and reload.
- **Actual:** only one of the two messages is present after reload —
  the other was overwritten under the same Hive key.

The codebase already treats this bug class as real (closed issue
`seed-topic-id-collision-same-millisecond`).

## Code analysis

- `conversation_memory.dart:61` — id derivation from
  `millisecondsSinceEpoch` alone (no uniqueness component).
- `conversation_repository.dart:13-14` — `box.put(id, message)`
  overwrites on key collision.

## Suggested approach

Append a uniqueness component to the id — e.g. a per-instance counter
or a short random suffix — so ids stay unique within a millisecond:
`'${sessionId}_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}'`.
Add a unit test that adds two messages back-to-back and asserts both
are present after `loadFromRepository()`.
