# Mentor chat: student and mentor messages render identically as full-width plain text

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-034257-3f02c61b/mentor_conversation_en_375_light.png (375px phone)
- build/screenshots/20261214-034257-3f02c61b/mentor_conversation_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-034257-3f02c61b/mentor_screen_en_375_light.png (375px phone)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble.build, ~lines 57-107)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble._buildContent, ~line 157)
- lib/features/mentor/presentation/mentor_screen.dart (_buildMessageList / ChatBubble usage, ~line 1276)

## Current
Despite the widget name, `ChatBubble` paints no bubble surface: it is a `Padding` > `Column(crossAxisAlignment: stretch)` with a sender row (icon + label) followed by the message content. Both roles therefore render as the same full-width, left-aligned text block - "You" and "Mentor" are distinguished only by a small icon/label, and at 1200 px every line runs the full 840 px content column. Student and mentor messages are visually indistinguishable, and there is no grouping affordance between consecutive messages.

## Proposed
Widget-level change in `chat_bubble.dart`, scoped so the tutor and quick-guide chats keep their current look:
- Add an optional `bubbleStyle` parameter (default `flat`, current behaviour). The mentor message list passes `bubbleStyle: bubble`.
- In bubble style: mentor/system messages get a `Container` with `surfaceContainer` fill, rounded corners (`AppRadius.mark`), 12 px padding and a max width (~0.85 of the column); student messages are end-aligned (`Align(alignment: AlignmentDirectional.centerEnd)`) with `secondaryContainer` fill and the same radius/padding. Keep the sender row and feedback actions inside the bubble, and let long mentor content still wrap up to the cap.
- Keep `RichContentRenderer` untouched so code blocks/tables keep working.

## Acceptance
- [ ] Phone 375px: student and mentor messages are visually distinct (alignment + fill) and never overflow the 12 px screen gutter
- [ ] Desktop 1200px+: bubbles are capped (not the full 840 px column) and end/start alignment is preserved in RTL
- [ ] Tutor and quick-guide chat goldens are unchanged (flat style remains the default)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
