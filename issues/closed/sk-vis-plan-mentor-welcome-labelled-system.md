# Mentor chat bubble labels the mentor as "System" with a person avatar

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z (took over from codex-vis-fixes, stale)
Shard: plan
Screenshots:
- build/screenshots/20261211-081018-a607143d/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-081018-a607143d/mentor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-081018-a607143d/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-081018-a607143d/mentor_screen_en_1200x2.0_light.png (1200px, text scale 2.0)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble, sender label ~line 71, `_buildAvatar` ~lines 142–156)
- lib/features/mentor/presentation/mentor_screen.dart (_sendWelcomeMessage, `role: MessageRole.mentor` ~line 195)

## Current
The welcome message is created with `MessageRole.mentor`, but `ChatBubble` only branches on student/tutor, so the mentor falls through to the system case: the first line inside the bubble reads "System" (en) / "Sistema" (es). The bubble avatar is a 32dp primaryContainer circle with `Icons.person`, while the AppBar header for the same entity uses `Icons.auto_awesome` in the primary color. The greeting "AI Mentor" is then repeated again as plain body text directly under the "System" label.

## Proposed
Widget-level change in `chat_bubble.dart`: add a mentor branch to the sender label and avatar. Label with a dedicated l10n key (e.g. `senderMentor` = "Mentor" / "Mentor IA"), or reuse the existing mentor greeting if a new key is unwanted; avatar `Icons.auto_awesome` on `tertiaryContainer`/`secondaryContainer` so it matches the AppBar identity. Keep the tutor (`smart_toy`) and system branches unchanged. Optionally drop the duplicated greeting line from the welcome message content in `mentor_screen.dart`.

## Acceptance
- [ ] Phone 375px: welcome bubble label reads "Mentor" (en) / "Mentor IA" (es), not "System"/"Sistema"
- [ ] Bubble avatar uses the same sparkle icon as the AppBar; system nudge messages still read "System"/"Sistema"
- [ ] Desktop 1200px+: same label/avatar, no overflow at text scale 2.0
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
