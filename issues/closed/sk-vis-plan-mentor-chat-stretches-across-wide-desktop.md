# Mentor chat and composer stretch across wide desktop screens
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z (took over from codex-vis-fixes, stale)
Shard: plan
Screenshots:
- build/screenshots/20261211-073342-284d9552/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-073342-284d9552/mentor_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-073342-284d9552/mentor_screen_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261211-073342-284d9552/mentor_screen_en_375_light.png (375px phone, reference)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (MentorScreen body `Column`, ~line 769; `ConversationInput`, ~line 818; `_buildMessageList`, ~line 1237)
- lib/core/widgets/conversation_input.dart (ConversationInput composer + send hint, ~line 128)

## Current
The mentor conversation has no width cap. At 1200 and 1920 the welcome bubble, the input pill and the "Press Enter to send, Ctrl+Enter for new line" hint all stretch across the full padded width (~1136px at 1200, ~1856px at 1920). Line lengths that long are hard to read, and the send button drifts far from the text it submits; the 375px layout reads correctly.

## Proposed
Center the conversation column on large screens:
- Wrap the `Expanded` message list and the `ConversationInput` in `Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: ResponsiveUtils.contentMaxWidth), child: ...))` (reuse the 840px helper introduced for the planner-wide issue if it lands first).
- Keep the existing list/screen padding inside the constraint so bubble insets stay unchanged on phones.

Screen-level change in `mentor_screen.dart`; the shared composer already sizes to its parent.

## Acceptance
- [ ] Phone 375px: unchanged - bubbles and composer fill the padded width
- [ ] Desktop 1200px+: message bubbles, composer and hint are centered in a column of at most 840px with the same paddings; no horizontal overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
