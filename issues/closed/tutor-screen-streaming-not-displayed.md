# TutorScreen: Streamed Tutor Replies Are Never Displayed Incrementally

**Severity:** minor
**Affected area:** Teaching — Tutor conversation UI
**Reported by:** codebase audit

## Description

`TutorScreen` consumes the chunk streams from `ConversationManager.sendMessage` / `processImage` but renders nothing until each stream completes. `ConversationManager` adds the assistant message to its in-memory history only after the stream ends, and `TutorScreen._sendText` writes every yielded chunk into a local `StringBuffer` that is never read or rendered. `_buildMessageList` renders `_manager!.messages` only, so while a reply is streaming the list contains just the student message — no typing indicator, no progressive text. The complete reply pops in at once when the stream closes. `ChatBubble`'s streaming UI (typing indicator, live-region semantics) is unreachable in the tutor flow, and `_buildAdaptiveChunks` deliberately paces chunks for slow learners, which makes the screen look frozen during the wait.

## Steps to reproduce

1. Open a lesson (TutorScreen) and send any message.
2. While the LLM streams, watch the message list: no new bubble and no typing indicator appears (with slow adaptive pace, per-chunk delays in `_buildAdaptiveChunks` stretch the silent wait to many seconds).
3. The full reply appears only after the stream finishes.
4. Same for the initial greeting, image capture, and drawing-canvas submission — all four streaming paths discard or fail to render chunks.

## Expected vs Actual

- **Expected:** a typing indicator appears immediately, then the reply renders progressively (exactly as in QuickGuide and Mentor screens, and as `ChatBubble` already supports).
- **Actual:** nothing is shown during streaming; the entire message appears at stream end.

## Code analysis

- `lib/features/teaching/services/conversation_manager.dart:254-276` — `sendMessage` accumulates chunks in `buffer` and re-yields the full accumulated text via `_buildAdaptiveChunks(buffer.toString())`, a shape that only makes sense for incremental display.
- `lib/features/teaching/services/conversation_manager.dart:287` — the assistant message is added to `_memory` only after the stream completes (line 280 on error), so `_manager.messages` has no assistant message while streaming.
- `lib/features/teaching/services/conversation_manager.dart:308-345` — `processImage` has the same yield-then-persist shape (yield at 330, persist at 343).
- `lib/features/teaching/services/conversation_manager.dart:351-367` — `_buildAdaptiveChunks` inserts `Future.delayed` per chunk for slow pace, making the missing streaming feedback more noticeable.
- `lib/features/teaching/presentation/tutor_screen.dart:231-239` — `_sendText` writes chunks to a local `StringBuffer` (line 233) that is never read; `setState(() {})` (237) only re-renders `_manager!.messages`.
- `lib/features/teaching/presentation/tutor_screen.dart:175-190` — `_sendInitialGreeting` has the same write-only buffer.
- `lib/features/teaching/presentation/tutor_screen.dart:327-331` and `362-374` — image/drawing paths discard chunks entirely (`await for (final _ in ...)`).
- `lib/features/teaching/presentation/tutor_screen.dart:1097-1098` — `_buildMessageList` renders `_manager!.messages` only; the State fields (57-75) hold no streaming text.
- `lib/features/teaching/presentation/widgets/chat_bubble.dart:158-189` — full streaming support (typing indicator when `isStreaming && content.isEmpty`; live-region `Semantics` while streaming) with no caller in the tutor flow.
- `lib/core/services/llm/llm_chat_service.dart:386-474` — `chatStream` only reads memory (`memory.getHistory()` at 467); nothing in the LLM layer creates a streaming placeholder.
- Working reference implementations: `lib/features/quickguide/presentation/quick_guide_screen.dart:119-194` (placeholder with `isStreaming: true` inserted up front, updated via `copyWith`, finalized at stream end) and `lib/features/mentor/presentation/mentor_screen.dart:291, 306-356`.

## Suggested approach

Mirror the QuickGuide/Mentor pattern in `TutorScreen`: before consuming the stream, insert a tutor `ConversationMessage` placeholder with `isStreaming: true` (kept in a screen-level message list or pushed into the manager), update it via `copyWith(content: buffer.toString())` on each chunk, and set `isStreaming: false` when the stream ends (including the error paths, which already call `addAssistantMessage`). `ChatBubble` then renders the typing indicator and progressive text with no widget changes. Add widget tests in `test/features/teaching/presentation/tutor_screen_test.dart` asserting that a tutor bubble appears with partial content mid-stream.
