# sendMessage re-emits the full accumulated buffer on every chunk — streamed tutor replies display duplicated text

**Severity:** major
**Affected area:** Teaching mode streaming — `ConversationManager.sendMessage` and every UI consumer of its stream (TutorScreen text, greeting, voice, image/drawing paths)
**Reported by:** codebase audit

## Description

`ConversationManager.sendMessage` accumulates the LLM response in a local `buffer` and, after **every** incoming chunk, calls `yield* _buildAdaptiveChunks(buffer.toString())`. `_buildAdaptiveChunks` iterates the passed string **from index 0** and yields substrings of the *entire* content-so-far. All UI consumers of this stream (e.g. `TutorScreen._sendText`) do `buffer.write(chunk)` — i.e. they **append** each yielded chunk to their own display buffer. The combination means the live streaming bubble shows the full response repeated once per streaming chunk, growing quadratically (e.g. a 3-chunk stream of "Hello world" renders as "Hel" + "Hello" + " wo" + "Hello" + " wor" + "ld" = "HelHello woHello world").

The persisted assistant message (memory) is correct — only the live streaming display (and any error-path partial display) is garbled. `processImage` in the same class streams correctly (`yield chunk;`, line 330), and `TutorScreen` appends chunks — so the two halves of the contract disagree only in `sendMessage`.

## Steps to reproduce

1. Open a lesson (Teaching mode) with any LLM provider configured.
2. Send a message whose reply streams in more than one chunk (any normal-length reply).
3. Watch the streaming tutor bubble: the already-received prefix is re-rendered (duplicated) each time a new chunk arrives. The final state is corrected only after the stream completes and `_finishStreamingExchange()` swaps in the persisted history.

## Expected vs Actual

- **Expected:** each byte of the LLM stream is yielded to the consumer exactly once, so the streaming bubble shows the reply growing incrementally (same as `processImage`).
- **Actual:** the full accumulated response is re-yielded (re-chunked) on every chunk; the UI appends, so the streamed text contains the full prefix repeated N times for an N-chunk reply.

## Code analysis

- `lib/features/teaching/services/conversation_manager.dart:267-275` — streaming loop: `buffer.write(chunk); if (buffer.length > 0) { yield* _buildAdaptiveChunks(buffer.toString()); }`. `buffer.toString()` is the whole response so far, not the delta.
- `lib/features/teaching/services/conversation_manager.dart:351-363` — `_buildAdaptiveChunks(fullContent)` starts at `int i = 0` and yields `fullContent.substring(i, end)` slices of the entire passed content; it has no notion of "already yielded" offset. The `reduceMotion` branch (line 352-354) `yield fullContent` — same duplication.
- `lib/features/teaching/presentation/tutor_screen.dart:246-253` (`_sendText`), `:196-198` (greeting), `:410-412` (image), `:456-466` (voice/drawing) — all consumers do `buffer.write(chunk); _updateStreamingMessage(buffer);` — pure append, which is correct only if each chunk is yielded once.
- `lib/features/teaching/services/conversation_manager.dart:330` — `processImage` yields raw `chunk`s and displays correctly, confirming the intended contract is "yield each chunk once".
- `test/features/teaching/services/conversation_manager_test.dart:256-259` — the only streaming assertion is `expect(chunks.isNotEmpty, isTrue)`, which cannot detect the duplication; a test asserting `chunks.join() == fakeResponse` would fail today.

## Suggested approach

1. Track how many characters have already been emitted (e.g. an `int _emitted` or a local `emitted` counter in `sendMessage`) and have `_buildAdaptiveChunks` yield only the new slice (`fullContent.substring(emitted)` re-chunked at the adaptive chunk size), or
2. Simplest: `yield chunk;` directly like `processImage` does, and drop the per-chunk `_buildAdaptiveChunks` call (keep it for the final content if adaptive pacing is still wanted at completion).
3. Add a regression test: fake `chatStream` yielding `['Hel', 'lo wo', 'rld']` and assert `chunks.join()` equals `'Hello world'` (and equals the persisted assistant message).
4. Verify with `flutter analyze` (must stay clean) and the existing conversation_manager tests.
