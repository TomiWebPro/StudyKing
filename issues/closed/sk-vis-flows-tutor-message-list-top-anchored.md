# Tutor conversation is top-anchored, leaving a large empty band above the composer

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (_buildMessageList / ListView.builder, ~line 1337; Expanded message area, ~line 982; _scrollToBottom, ~line 855)

## Current
The message list is a plain `ListView.builder` (not reversed, no bottom alignment) inside the `Expanded` chat area. With a short conversation the bubbles are pinned to the top while the composer stays at the bottom of the screen. Measured on the 2x PNGs: at 375x800 the last bubble ends at y≈382.5dp while the composer field starts at y≈708dp, i.e. ~325dp (41%) of blank space. The gap grows to ~589dp at 768x1024 and 1920x1080 and ~409dp at 1440x900. It reads as if the conversation ended mid-screen.

## Proposed
Bottom-anchor the conversation above the composer:
- `reverse: true` with reversed index iteration (and retarget `_scrollToBottom` to offset 0), or
- wrap the list in `LayoutBuilder` + `SingleChildScrollView` + `ConstrainedBox(minHeight: constraints.maxHeight)` + `Column(mainAxisAlignment: end)` so the existing scroll logic stays untouched.

Screen-level change in `tutor_screen.dart`; keep auto-follow for streaming messages and long conversations scrollable.

## Acceptance
- [ ] Phone 375px: short conversation sits directly above the composer; long conversations still scroll and auto-follow new messages
- [ ] Desktop 1200px+: no empty band between conversation and composer at 768/1440/1920; `es` renders identically
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
