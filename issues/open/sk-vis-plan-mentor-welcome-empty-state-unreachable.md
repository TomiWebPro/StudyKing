# Mentor: the centered welcome empty state (with capability chips) is unreachable in the app

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-034257-3f02c61b/mentor_empty_en_375_light.png (375px phone)
- build/screenshots/20261214-034257-3f02c61b/mentor_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-034257-3f02c61b/mentor_screen_en_375_light.png (375px phone, real screen)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_maybeSendWelcome: `if (loadedMessages.isEmpty && _messages.isEmpty) _sendWelcomeMessage()`, ~lines 187-188)
- lib/features/mentor/presentation/mentor_screen.dart (_clearConversation re-sends the welcome, ~lines 230-250)
- lib/features/mentor/presentation/mentor_screen.dart (body: `_messages.isEmpty ? MentorWelcome(...) : _buildMessageList(...)`, ~lines 822-830)
- lib/features/mentor/presentation/mentor_screen.dart (MentorWelcome + capability chips, ~lines 1736-1812)
- test/features/visual_states_golden_test.dart (mentor_empty fixture renders MentorWelcome directly, ~line 194)

## Current
`MentorWelcome` is only shown when `_messages.isEmpty`, but the mentor screen adds a welcome `ChatMessageData` as soon as initialization finds no history, and again after Clear conversation. In practice `_messages` is never empty on the initialized screen, so the centered welcome with the "Schedule / View Progress / Study topics" chips exists only in the `mentor_empty` golden - the real `mentor_screen` golden shows the top-anchored welcome message instead. The three capability shortcuts are dead UI, and the empty-state golden tests a state users cannot reach.

## Proposed
Decide the intended landing experience and make the code and goldens agree, at screen level:
- Option A (keep the chips): track a `_hasUserSentMessage` flag and render `MentorWelcome` until the first student message is sent (still append the welcome text to the transcript, or move it into `MentorWelcome`), then switch to the message list. Re-send/show it again after Clear.
- Option B (drop the chips): remove `MentorWelcome` and its chips, delete the `mentor_empty` golden, and rely on the welcome chat message. Do not keep a golden for a state that cannot occur.

## Acceptance
- [ ] Phone 375px: the state shown in `mentor_empty` is reachable in the running app (or the golden is removed with the widget)
- [ ] Desktop 1200px+: the welcome/chips layout stays centered in the 840 px column and does not overflow
- [ ] Capability chips trigger the same actions as today (schedule, progress, topics)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
