# Mentor welcome bubble is clipped at 2.0x text scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200x1.5_light.png (1200px desktop, 1.5x reference)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_sendWelcomeMessage ~line 202, _buildMessageList ~line 1350, _scrollToBottom ~line 675)

## Current

At 2.0x text scale the welcome bubble is cut off at the bottom edge of the message list: its last line (`How can I help you today?`) is sliced horizontally mid-glyph and the bubble background ends flat with no rounded bottom corners. At 1.5x the same bubble is complete, keeps its rounded corners, and has room below it. OCR reads the line cleanly at 1.5x but garbles it at 2.0x, confirming the cut.

Cause: `_sendWelcomeMessage` appends the welcome message but never calls `_scrollToBottom()`, so the list stays at offset 0 while the bubble at 2x is taller than the viewport. The message list also has no bottom padding that accounts for the composer, so the newest bubble cannot scroll clear of it.

## Proposed

Screen-level fix in `MentorScreen`:

- After adding the welcome message, call `_scrollToBottom()` in a post-frame callback (same pattern as the other message paths).
- Add bottom padding to `_buildMessageList` equal to the composer height + safe-area inset, so the last bubble can scroll fully above the composer at any text scale.
- Keep the welcome bubble's rounded corners visible at 2x.

## Acceptance

- [ ] Phone 375px: add a 375 px / 2.0x golden; the welcome bubble is fully visible (rounded bottom) and scrolls clear of the composer in `en` and `es`.
- [ ] Desktop 1200px+: at 2.0x the last welcome line is fully readable and not cut by the composer.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
