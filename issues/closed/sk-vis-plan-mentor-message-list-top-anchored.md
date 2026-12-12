# Mentor message list is top-anchored: the welcome bubble floats at the top with 224-520dp of empty space above the composer

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildMessageList, `ListView.builder` ~line 1353 - not reversed, no bottom alignment)
- lib/features/mentor/presentation/mentor_screen.dart (`Expanded` message area in `build` ~line 834)
- lib/features/mentor/presentation/mentor_screen.dart (_sendWelcomeMessage ~line 202 - always inserts the first bubble)

## Current
The message list renders from the top of its `Expanded` area while the composer is pinned to the bottom, so a short conversation is split into two far-apart zones. Measured on the current goldens (2x device pixels, converted to dp):

| viewport | welcome bubble | composer pill top | empty gap |
|---|---|---|---|
| 375x800 | y ≈ 168-411.5 | y ≈ 708 | ≈ 296dp (37%) |
| 768x1024 | y ≈ 184-435.5 | y ≈ 956 | ≈ 520dp (51%) |
| 1200x800 | y ≈ 240-507.5 | y ≈ 732 | ≈ 224dp (28%) |
| 1920x1080 | y ≈ 240-507.5 | y ≈ 1012 | ≈ 504dp (47%) |

Because the welcome message is always inserted on first open (`_sendWelcomeMessage`), the chat area is never empty in practice: the friendly centered empty state (`_buildEmptyState`: sparkle icon, subtitle, capability chips) is replaced by one top-anchored bubble and a mostly blank window. When the user sends their first message, the reply also appears at the top, far from the composer where they are typing.

## Proposed
Keep the `ListView` for long conversations but anchor short content to the bottom, the standard chat pattern:

- Preferred: make the list `reverse: true` and iterate messages in reverse index order (`_messages[_messages.length - 1 - index]`), so the newest message sits just above the composer and the list naturally starts scrolled to the bottom. Keep `padding: ResponsiveUtils.listPadding(context)`.
- Alternative (smaller diff): wrap the list in `LayoutBuilder` + `SingleChildScrollView` + `ConstrainedBox(minHeight: constraints.maxHeight)` + `Column(mainAxisAlignment: MainAxisAlignment.end)` when the content is shorter than the viewport.
- If bottom-anchoring the welcome bubble is considered wrong, vertically center the welcome bubble instead so it matches the centered empty state, and switch to bottom-anchored once the user has sent a message.

This is a screen-level change in `mentor_screen.dart` only; the shared `ChatBubble` and `ConversationInput` are unchanged. If the same anchoring change is wanted for the tutor screen, that is a separate flows-shard issue.

## Acceptance
- [ ] Phone 375px: with only the welcome message, the gap between the bubble and the composer is ≤24dp (or the bubble is vertically centered); the empty state is unchanged in `en` and `es`
- [ ] Desktop 1200px/1920px: the empty area no longer grows with window height (gap ≤24dp with a single message, same as phone)
- [ ] Long conversations: message order is unchanged top-to-bottom, new messages auto-scroll into view, and no jump/flicker occurs when the first user message is sent
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
