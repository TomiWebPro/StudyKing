# Tutor message actions split across two rows and two alignments

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (read-aloud `Align`, ~lines 94-104; `_buildMessageFeedback`, ~lines 110-152)

## Current
For tutor messages the read-aloud `IconButton` is wrapped in `Align(alignment: AlignmentDirectional.bottomEnd)`, while the thumbs-up/down `Row` returned by `_buildMessageFeedback` is not wrapped and therefore inherits the bubble Column's `crossAxisAlignment.start`. The two action groups are laid out as separate children of the Column, so:

- In the 375 golden (voice output disabled) the thumbs row is a full 48dp row pinned to the **start** of the bubble: the bubble measures ~123 logical px tall for ~40px of text, with the two 16px glyphs floating at the bottom-left, far from the bubble's trailing edge.
- With voice output enabled, the read-aloud button adds a **second** 48dp row, end-aligned, so the actions occupy up to ~96 logical px below the text, in opposite alignments (speak right, thumbs left).
- The same widget is shared with the mentor chat, so the inconsistency applies there too.

## Proposed
Render all message actions as a single trailing row instead of stacking them:

```dart
final hasActions = !isStudent && !message.isStreaming &&
    (onSpeak != null || onThumbsUp != null || onThumbsDown != null);

if (hasActions)
  Align(
    alignment: AlignmentDirectional.bottomEnd,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onSpeak != null) _speakButton(...),
        if (onThumbsUp != null) _feedbackButton(Icons.thumb_up_outlined, onThumbsUp),
        if (onThumbsDown != null) _feedbackButton(Icons.thumb_down_outlined, onThumbsDown),
      ],
    ),
  )
```

Keep each button's 48x48 minimum constraints for tap targets, but share the row so only one 48dp action band exists and it is end-aligned. Widget-level change in `chat_bubble.dart`; no change to the message text or bubble width.

## Acceptance
- [ ] Phone 375px: the tutor bubble shows exactly one action row, end-aligned (speak, thumbs-up, thumbs-down in reading order); no second 48dp row when voice output is enabled
- [ ] Desktop 1200px+: same single trailing row; message text and bubble width unchanged
- [ ] Each action still has a tap target of at least 48x48
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
