# Mentor mode has no text-to-speech output — voice conversation is one-directional

Status: claimed by sk-tts-solidifier at 2026-10-16T05:43:39Z
## Vision ref

`agent_must_read.md` §100 (Platform interaction modes):
> "The platform should support both forms of interaction:
> - typed input
> - voice conversation
> - speech-to-text and text-to-speech"

`agent_must_read.md` §100 (Teaching Mode):
> "engage in real-time back-and-forth discussion through both text and voice"

`agent_must_read.md` §100 (Mentor Mode):
> "This mode exists to support the student outside of lessons and should
> function more like an intelligent academic mentor, planner, and assistant."

`docs/vision_next_term.md` §4.3:
> "CPU-aware deferral + heavy prep tools" — implies off-period work can
> run voice-capable agents.

## Closeness: MISSING

The mentor screen (`mentor_screen.dart`) supports **speech-to-text** (voice input)
via `_buildVoiceButton()` (`mentor_screen.dart:661-698`) which calls
`voiceService.startListening()` — the student can speak to the mentor and their
speech is transcribed into the text input field.

However, the mentor screen has **no text-to-speech** (voice output) — AI responses
are only displayed as text bubbles, never spoken aloud. The `ChatBubble` widget
(`chat_bubble.dart:16-25, 85-96`) already supports an `onSpeak` callback and
renders a speaker icon button when it is provided, but `mentor_screen.dart:1240`
creates `ChatBubble` without passing `onSpeak`:

```dart
child: ChatBubble(message: chatMsg.message, reduceMotion: reduceMotion),
```

No `_voiceOutputEnabled` flag, no volume toggle, and no `speak()` calls exist
anywhere in the mentor screen. The `VoiceService.speak()` method
(`voice_service.dart:250-273`) and its `flutter_tts` engine are fully implemented
but simply never invoked from mentor mode.

By contrast, the **teaching mode** is fully wired:
- `_voiceOutputEnabled` flag (`tutor_screen.dart:82`)
- Volume toggle button (`tutor_screen.dart:848-857`)
- `onSpeak` callback on `ChatBubble` (`tutor_screen.dart:1239-1240`):
  ```dart
  onSpeak: isTutor && _voiceOutputEnabled && !msg.isStreaming && msg.content.isNotEmpty
      ? () => ref.read(voiceServiceProvider).speak(msg.content, localeName: l10n.localeName)
      : null,
  ```
- `ConversationManager.enableVoiceOutput` + `_speakResponse()` (`conversation_manager.dart:37, 306-316`)

The gap is not a missing capability — the TTS infrastructure (`VoiceService`,
`ChatBubble.onSpeak`, `flutter_tts`) all exist and are production-ready in
teaching mode. The mentor screen simply never wires them together.

## Severity

Major — breaks the "voice conversation" interaction mode for mentor mode.
A student who uses voice input in the mentor receives only text responses —
the conversational loop is incomplete. This is especially problematic for
students who rely on voice output (visual impairments, language learners,
or mobile-first users who prefer hands-free interaction).

## Affected area

`lib/features/mentor/presentation/mentor_screen.dart` — missing voice output
toggle, missing `onSpeak` callback on `ChatBubble`, no `VoiceService.speak()`
calls.
`lib/features/mentor/data/models/chat_message_data.dart` — no voice-output
state field (the model only carries `message` and `isComplete`).
`lib/features/teaching/presentation/widgets/chat_bubble.dart` — already
supports `onSpeak` (lines 16, 25, 85-96) but it is not used by the mentor.

## Student impact

A student opens the mentor on a bus ride, taps the microphone icon, and says:
"What are my weak topics?" The mentor transcribes the speech, processes it via
the LLM, and displays the text response — but never speaks it aloud. The student
must read the screen instead of hearing the answer, breaking the "voice
conversation" flow that the vision demands. The `VoiceService` hardware
(`flutter_tts`) is initialized but `speak()` is never called.

For students with visual impairments or reading difficulties, this makes the
mentor inaccessible via voice. For language learners, TTS with locale-aware
pronunciation (already wired in `VoiceService._localeForTts`) would reinforce
pronunciation during mentor conversations.

## Steps to reproduce

1. Open the mentor screen on a device with TTS support (Android/iOS/macOS).
2. Tap the microphone icon (`mentor_screen.dart:666-698`) — speech-to-text
   input works: spoken words are transcribed into the text field.
3. Submit the transcribed message.
4. Observe: the mentor's response is displayed as text only. There is no
   "volume_up" speaker icon on the response bubble, and no audio is spoken.

## Expected per vision vs Actual

- **Expected:** The mentor screen has a voice-output toggle (mirroring
  `tutor_screen.dart:848-857`). When enabled, each mentor response bubble
  displays a speaker icon (`chat_bubble.dart:85-96`) and tapping it (or
  auto-playing on receipt) calls `voiceService.speak(content, localeName)`
  to read the response aloud in the student's locale.
- **Actual:** `mentor_screen.dart:1240` creates `ChatBubble` without `onSpeak`.
  No `_voiceOutputEnabled` flag exists (`grep -rn "_voiceOutputEnabled"
  lib/features/mentor/` → zero matches). No `speak()` calls exist anywhere
  in the mentor feature (`grep -rn "\.speak(" lib/features/mentor/` → zero
  matches). The mentor's `VoiceService` is only used for STT input.

## Code analysis

- `lib/features/mentor/presentation/mentor_screen.dart:661-698` —
  `_buildVoiceButton()` handles STT input only (`startListening`,
  `stopListening`, `transcribedText` stream). No `speak()` call.
- `lib/features/mentor/presentation/mentor_screen.dart:1240` —
  `ChatBubble(message: chatMsg.message, reduceMotion: reduceMotion)` —
  `onSpeak` parameter omitted.
- `lib/features/mentor/presentation/mentor_screen.dart:82` —
  NO `_voiceOutputEnabled` field (compare with `tutor_screen.dart:82`).
- `lib/features/teaching/presentation/widgets/chat_bubble.dart:16` —
  `final VoidCallback? onSpeak;` — the parameter exists and renders a
  speaker icon button at `chat_bubble.dart:85-96`.
- `lib/features/teaching/presentation/tutor_screen.dart:82, 848-857` —
  teaching mode implements `_voiceOutputEnabled` + toggle button.
- `lib/features/teaching/presentation/tutor_screen.dart:1239-1240` —
  teaching mode passes `onSpeak` to `ChatBubble`.
- `lib/core/services/voice_service.dart:250-273` — `VoiceService.speak()`
  with locale-aware TTS already implemented.
- `grep -rn "speak\|enableVoiceOutput\|voiceOutput\|volume_up" lib/features/mentor/`
  → zero matches in mentor feature.

## Solidification criteria

A student opens the mentor, taps a voice-output toggle (mirroring the teaching
mode's `Icons.volume_up` / `Icons.volume_off` button), and hears the mentor's
responses spoken aloud in their locale. Specifically:

1. Add `_voiceOutputEnabled` bool field + toggle button to `mentor_screen.dart`
   (mirroring `tutor_screen.dart:82-93` and `tutor_screen.dart:848-857`).
2. Pass `onSpeak` to `ChatBubble` at `mentor_screen.dart:1240` when
   `_voiceOutputEnabled` is true and the message is from the mentor (not
   streaming, content non-empty):
   ```dart
   onSpeak: isMentor && _voiceOutputEnabled && !msg.isStreaming && msg.content.isNotEmpty
       ? () => ref.read(voiceServiceProvider).speak(msg.content, localeName: l10n.localeName)
       : null,
   ```
3. A widget test asserts: when voice output is enabled and a mentor message
   is rendered, a speaker icon (`Icons.volume_up`) is present on the bubble;
   tapping it invokes `VoiceService.speak`.
