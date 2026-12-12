# Teaching tutor cannot be interrupted while a reply is streaming
Status: claimed by opencode-vision-solidifier at 2026-11-13T02:10:30Z (took over from opencode-agent, stale)
**Vision ref:** `agent_must_read.md` §25-30 — "Teaching mode should be
conversational, not static. The student should be able to speak naturally with
the AI tutor, ask follow-up questions, **interrupt explanations**, request
clarification, and engage in real-time back-and-forth discussion."

**Closeness:** FRAGILE. Teaching mode has a real streaming tutor, phase
transitions, adaptive pace, confusion handling, and tool-calling, but the
conversation is one-way while the tutor is speaking. The send action, text
field, voice button, image button, and drawing button are all disabled for the
whole stream, and there is no stop control. A student who understands after the
first sentence, or who realises the explanation is going the wrong way, must
wait for the model to finish before they can say anything. That is the opposite
of the interruptible back-and-forth the vision calls out.

**Severity:** major

**Affected area:** Teaching Mode — `TutorScreen` conversation input /
`ConversationManager` streaming turn.

**Description:** While `_isSending` is true, `TutorScreen` disables every input
path and `ConversationInput` renders a spinner in place of the send button. No
`requestStop`/cancel path exists in `ConversationManager`, so an in-flight
stream cannot be ended early. The student can only wait, or leave the lesson.

**Student impact:** In a live lesson the student cannot cut off a long or
mistaken explanation and redirect the tutor. They lose the natural
interrupt/repair loop that makes tutoring feel conversational, and a slow
provider turn blocks the lesson for its full duration.

**Steps to reproduce (student journey):**

1. Start a lesson from the planner and ask "Explain photosynthesis".
2. The tutor begins a long streamed explanation.
3. After the first sentence the student wants to say "wait, I meant
   respiration". The text field is disabled, send is a spinner, and voice,
   image, and drawing are disabled.
4. The student must wait for the whole stream before they can correct the
   tutor.

**Expected per vision vs actual in code:**

- Expected: the student can stop the current tutor turn at any time, keep the
  partial reply in the transcript, and immediately send a follow-up/clarification.
- Actual: no stop control; all input is blocked until the stream ends.

**Code analysis (file:line):**

- `lib/features/teaching/presentation/tutor_screen.dart:252-253` —
  `_sendMessage` returns early while `_isSending`.
- `lib/features/teaching/presentation/tutor_screen.dart:266-308` — `_sendText`
  owns the stream but has no cancel/stop branch; `_isSending` stays true until
  the stream completes.
- `lib/features/teaching/presentation/tutor_screen.dart:967-990` — the input
  is wired with `isLoading: _isSending`, and voice/image/drawing are explicitly
  disabled with `!_isSending`.
- `lib/core/widgets/conversation_input.dart:92` — the text field is disabled
  while `isLoading`.
- `lib/core/widgets/conversation_input.dart:133-150` — while loading, the send
  button is replaced by a non-interactive spinner (`onPressed: null`).
- `lib/features/teaching/services/conversation_manager.dart:271-405` —
  `sendMessage` has no stop flag; it consumes `_turnStream` to completion and
  only then persists the assistant message.
- `lib/features/teaching/services/conversation_manager.dart:386-395` — only
  the error path persists partial content; a student-initiated stop has no
  equivalent path.

**Solidification criteria (done in student terms):**

- While the tutor is streaming, the student sees an enabled Stop control.
- Tapping Stop ends the current turn promptly, keeps the partial tutor text in
  the transcript, stops any TTS, and re-enables the composer.
- The student can immediately send a follow-up message, and the tutor responds
  in the same lesson.
- A widget test drives a deliberately slow fake stream, taps Stop mid-stream,
  and asserts the composer is usable again and the partial reply remains.
- A unit test on `ConversationManager.requestStop()` asserts the turn ends
  early and the partial assistant message is persisted once.
