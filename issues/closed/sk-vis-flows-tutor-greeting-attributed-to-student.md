# Tutor opening prompt is rendered as the student's own chat message

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (_sendInitialGreeting, ~lines 200-216; _studentMessage, ~lines 344-351; _beginStreamingExchange, ~lines 365-371)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (role branches / sender label / alignment, ~lines 35-75)

## Current
When the tutor screen opens, the app composes its own kickoff line ("Ready to learn about <topic>?" / "¿Listo para aprender sobre <topic>?") and sends it on the student's behalf:

```dart
final greeting = widget.scheduledSessionId != null
    ? l10n.scheduledLessonGreeting(widget.topicTitle)
    : l10n.readyToLearnAbout(widget.topicTitle);
_beginStreamingExchange(studentContent: greeting);
```

`_beginStreamingExchange` appends `_studentMessage(greeting)`, whose `role` is `MessageRole.student`. `ChatBubble` therefore renders it exactly like something the student typed: "You" / "Tú" sender label, person avatar, `primaryContainer` fill and right alignment. The student never wrote it, and because it goes through `manager.sendMessage(greeting)` it is also persisted in the conversation transcript, so the session history and summary attribute the app's words to the student.

At 375px this fake student bubble takes a full bubble row directly above the tutor's actual answer (visible in the en and es goldens), pushing the real content down; at 1200px it is the only student bubble in the whole conversation, which makes the transcript look like the student interrupted before the tutor said anything.

## Proposed
Keep the kickoff turn for the LLM if it is needed, but do not present it as a student message. Widget/screen-level change in `tutor_screen.dart`:

- Track the auto-greeting message id and skip it when building `_displayMessages` (or pass `studentContent: null` and let the manager's tutor greeting be the only visible message), or
- If the kickoff must stay visible, render it as a neutral system/intro line (muted `surfaceContainerHighest`, no person avatar, no "You"/"Tú" label, centered or start-aligned) instead of the student's primary-colored bubble.

Do not change how real student turns are rendered.

## Acceptance
- [ ] Phone 375px: the opening exchange shows no "You"/"Tú" bubble containing the app-authored greeting, in en and es; only real student input is styled as a student message
- [ ] Desktop 1200px+: same rule; the transcript does not start with a fabricated student turn (or it is visibly a system kickoff, not a student bubble)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
