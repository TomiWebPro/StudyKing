# Mentor goldens never render a real conversation - chat bubbles, retry banner and upcoming lessons are unverified

Status: claimed by codex-dec13 at 2026-12-13T00:15:06Z
Shard: plan
Screenshots:
- build/screenshots/20261213-000043-263f1012/mentor_screen_en_375_light.png (375px phone, welcome bubble + suggested action only)
- build/screenshots/20261213-000043-263f1012/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-000043-263f1012/mentor_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261213-000043-263f1012/mentor_empty_en_375_light.png (375px phone, welcome widget only)

Source:
- test/features/mentor/presentation/mentor_screen_golden_test.dart (single visualMatrix over _buildMentorScreen, ~lines 100-103)
- lib/features/mentor/presentation/mentor_screen.dart (_buildMessageList, ~line 1230; _buildRetryBanner, ~line 1078; _buildRescheduleSection, ~line 1141)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble)

## Current
The mentor matrix renders one synthetic situation: the welcome system bubble ("I can help with...") plus the suggested-action card - no student message, no mentor reply, no streaming message, no multi-bubble history. The chat list, which is the core of the screen, is visually untested: bubble alignment and width, long multi-paragraph replies, the dismissable error bubble, the retry banner (`_pendingRetryText != null`, line 810) and the upcoming-lessons/reschedule card (`_upcomingLessons`, line 811) never appear in any PNG at any size or locale. At 2.0x on 375 the message viewport is squeezed to a couple of lines by the suggested-action card (visible in `mentor_screen_en_375x2.0_light`), which is exactly the kind of layout a golden should pin.

## Proposed
Test-level upgrade in `mentor_screen_golden_test.dart` / `mentor_screen_test_helpers.dart`:
- Seed the mentor's conversation history with a student question and a long mentor answer, and export a `mentor_conversation_*` family.
- Add one state with `_pendingRetryText` set (retry banner) and one with `_upcomingLessons` populated (reschedule card), driving them through the existing fakes instead of hand-built widgets.
- Keep the current welcome-state PNGs unchanged; extend the matrix at en/375/light, en/1200/light and es/375/light so long es strings are covered.

## Acceptance
- [ ] Phone 375px: `mentor_conversation` golden shows at least two aligned bubbles (student + mentor) with a long multi-paragraph reply and no overflow, in en and es
- [ ] Phone 375px: the retry banner and the upcoming-lessons card each appear in at least one golden
- [ ] Desktop 1200px+: the same states render inside the 840dp column without overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
