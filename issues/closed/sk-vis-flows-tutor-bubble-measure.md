# Tutor chat bubbles run to ~1000px wide at desktop, far past a readable measure
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone, reference)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text scale)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (bubble `Container` inside `Flexible`, ~lines 45-116)
- lib/features/teaching/presentation/tutor_screen.dart (`_buildMessageList`, ~lines 1327-1373; centered body `ConstrainedBox`, ~lines 958-963)

## Current

`ChatBubble` only limits itself by the available row width (`Flexible`), with no
upper bound on the text measure. At 1200px desktop the 2.0x golden shows a
single tutor bubble spanning roughly 1040 logical px (x≈52–1092), i.e. well over
100 characters per line at bodyMedium. Even after the body is capped to the
1024px flow column, the bubble can still reach ~888 logical px
(1024 − 2×32 list padding − 2×16 bubble padding − 32 avatar − 8 gap), so the
pending centering fix reduces but does not solve it. At 375px the bubble is
already at its natural limit (~299px) and looks fine; the defect only appears
from tablet width up.

## Proposed

Cap the bubble surface, not the row: wrap the bubble `Container` in
`ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640))` (≈90
characters at 14sp; 600–680 is equally acceptable). Keep the `Row` alignment so
student bubbles stay right-aligned and tutor bubbles stay left-aligned, and
keep the avatar outside the cap. Rich content (code blocks/tables) should
remain able to use the cap and scroll horizontally if wider. Scope:
widget-level (`ChatBubble`), optionally a `maxWidth` parameter defaulting to
640.

## Acceptance

- [ ] Phone 375px: bubble geometry unchanged (cap never binds below ~700px)
- [ ] Desktop 1200px+: longest tutor/student message bubble is ≤640 logical px wide; avatars stay aligned to the bubble's top corner
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
