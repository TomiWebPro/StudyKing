# Every chat bubble repeats the sender name on top of avatar, colour and alignment
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (`sender` switch, ~lines 38-43; `showSender` render, ~lines 80-92; avatar, ~lines 57 and 154-184; role colour/alignment, ~lines 52-75)

## Current

`ChatBubble.showSender` defaults to true and `_buildMessageList` never passes
it, so every message renders a bold `Tutor` / `You` label above its content.
The same role is already encoded three more ways in the same bubble: a 32px
avatar, a distinct fill (`primaryContainer` vs `surfaceContainerHighest`) and
left/right alignment. In a one-to-one tutoring conversation this is pure
repetition, and at 375px the label consumes a line of vertical space in every
bubble. It also becomes misleading when the tutor posts several messages in a
row ("Tutor" repeated N times).

## Proposed

Drop the per-bubble sender label, or show it only on the first bubble of a
consecutive same-role run: compute `showSender` in `_buildMessageList` from
`index == 0 || messages[index-1].role != msg.role` and pass it to `ChatBubble`
(keep the avatar on every message so groups remain scannable). Scope:
widget-level (`ChatBubble`) plus a one-line change at the call site
(`tutor_screen.dart`).

## Acceptance

- [ ] Phone 375px: consecutive tutor messages show the sender label once (or not at all), and bubbles reclaim the freed vertical space
- [ ] Desktop 1200px+: same grouping behaviour; avatar still marks each message
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
