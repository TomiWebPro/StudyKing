# Mentor at 2.0x text: welcome message opens scrolled to its end, sender header off-screen

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-064108-5f3a7d30/mentor_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-064108-5f3a7d30/mentor_screen_en_375x2.0_dark.png (375px phone, 2.0x text, dark)
- build/screenshots/20261214-064108-5f3a7d30/mentor_screen_en_375x1.5_light.png (375px phone, 1.5x text)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildMessageList, reverse: true ListView.builder, ~lines 1261-1274)
- lib/features/mentor/presentation/mentor_screen.dart (_scrollToBottom jumps to minScrollExtent, ~lines 687-704)
- lib/features/mentor/presentation/mentor_screen.dart (_sendWelcomeMessage appends the welcome then calls _scrollToBottom, ~lines 208-228)

## Current
The message list is `reverse: true`, so scroll offset 0 is the *end* of the content and the screen opens there. The welcome bubble (`mentorWelcomeFull`: greeting + a 5-bullet "I can help with:" body + closing question) is taller than the message viewport at 2.0x on a 375px phone. The first thing the user sees is therefore the tail of the welcome; the "AI Mentor" sender row and the greeting are above the fold and the user must scroll *up* to read the message from the start. `_scrollToBottom()` jumping to `minScrollExtent` reinforces this. At 1.0x the message fits, so the defect only appears at large text scales.

## Proposed
Screen-level change in `mentor_screen.dart`: add a `_scrollToStart()` helper that jumps to `position.maxScrollExtent` (the visual start in a reversed list) and call it from `_sendWelcomeMessage` after appending the welcome, instead of `_scrollToBottom()`. Keep `_scrollToBottom()` for messages that follow a user send. Respect `reduceMotion` the same way `_scrollToBottom` does.

## Acceptance
- [ ] Phone 375px @ 2.0x: the welcome opens showing the sender header and greeting first, with the normal 8dp top padding; no scrolling up is needed in en or es
- [ ] Desktop 1200px+: unchanged - welcome fully visible and composer stays anchored
- [ ] Sending a user message still scrolls to the newest message (bottom), and long conversations keep newest-just-above-composer order
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
