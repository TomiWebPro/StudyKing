# Tutor bubbles with feedback actions stretch to the 640 dp cap instead of hugging their text

Status: claimed by codex-study at 2026-12-12T10:38:16Z
Shard: flows
Screenshots:
- build/screenshots/20261212-083251-ada569b8/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-083251-ada569b8/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble, action `Align` ~line 103)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (_buildMessageFeedback, ~line 118)

## Current

In `tutor_screen_en_1200_light.png` the tutor message bubble measures exactly 640 logical px wide (pixel-measured, the bubble `Container` `maxWidth` cap), even though its longest text line ends ~21 dp before the inner edge. At 375px the same bubble fills the entire available width (311 dp measured; text needs ~301 dp). The cause is the feedback-action wrapper: `Align(alignment: centerEnd, child: _buildMessageFeedback(...))` has no `widthFactor`, so `Align` expands to the incoming max width inside the bubble `Column`, and that expanded width becomes the `Column`'s (and therefore the bubble's) width. Student bubbles, which have no action row, hug their text, so the chat mixes content-sized and cap-sized bubbles. Any short tutor reply ("Got it!", "Correct!") that shows speak/thumbs actions will render as a nearly empty 640 dp-wide box on desktop.

## Proposed

Stop the action row from driving the bubble width; keep it end-aligned. Minimal widget-level fix in `chat_bubble.dart`: use `Align(alignment: AlignmentDirectional.centerEnd, widthFactor: 1, child: _buildMessageFeedback(context))` so the `Align` sizes to the action row instead of the max constraint and the bubble Column sizes to its widest real child (text or actions). Do not wrap the whole bubble in `IntrinsicWidth` (it would fight text wrapping for long content). Scope: widget-level (`ChatBubble`), shared with the mentor chat.

## Acceptance

- [ ] Phone 375px: bubble width equals content width (text + padding) whenever text is shorter than the available width; action row stays end-aligned inside the bubble
- [ ] Desktop 1200px+: a short tutor reply with actions is substantially narrower than 640 dp; long messages still cap at 640 dp
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
