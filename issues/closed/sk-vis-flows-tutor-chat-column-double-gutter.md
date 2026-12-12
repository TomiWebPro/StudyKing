# Tutor chat column is inset twice, diverging from header and composer

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (_buildMessageList, ~line 1337)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble.build, ~line 45)

## Current
The message list already applies the screen gutter:

```dart
ListView.builder(
  ...
  padding: ResponsiveUtils.listPadding(context), // 12/16/24/32 horizontal
```

and every `ChatBubble` adds a second horizontal inset on top:

```dart
padding: EdgeInsetsDirectional.only(
  start: ResponsiveUtils.screenPadding(context).horizontal / 2,
  end: ResponsiveUtils.screenPadding(context).horizontal / 2,
  bottom: 8,
),
```

Because `EdgeInsets.horizontal` is left + right, `screenPadding.horizontal / 2` is another 12/16/24/32 - so the chat column inset is exactly twice the composer's `screenPadding` (24 vs 12dp at 375; 64 vs 32dp at 1200+), and twice the phase indicator's `screenPadding.horizontal / 2` (12dp at 375). Measured in the goldens: the first tutor avatar's left edge is 20 logical px at 375 and 52 logical px at 1200/1920, while the composer `Container` starts at the screen padding. Three different gutters (composer 12 / phase 12 / chat 20-24dp at phone) on one screen make the conversation look detached from the composer it belongs to, and the mismatch grows with window width.

## Proposed
Remove the extra horizontal padding from `ChatBubble` (keep `bottom: 8`), so the `ListView`'s `listPadding` is the single source of the chat gutter and matches the composer and phase indicator. If bubbles should deliberately sit narrower than the composer, express that once at the list level (e.g. `listPadding` plus one named constant) instead of nesting a second padding derived from `screenPadding`. Widget-level change in `chat_bubble.dart`; no screen-level layout change needed.

## Acceptance
- [ ] Phone 375px: avatar/bubble left edge aligns with the composer container's 12dp gutter (single inset), in en and es.
- [ ] Desktop 1200px+: chat column inset equals the composer's 32dp gutter; no element stacks two paddings derived from the same screen padding.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
