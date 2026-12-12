# Student avatar shares the bubble fill, so it reads as part of the bubble

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (`ChatBubble` bubble color `primaryContainer` for students, ~lines 63–68)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (`_buildAvatar`, student avatar `backgroundColor: primaryContainer`, ~lines 171–183)

## Current

On outgoing (student) messages the bubble and its avatar use the same fill, separated by only the 8px row gap: measured on a row through the avatar in `tutor_screen_en_375_light.png`, bubble `#eaddff` ends at x=629, background gap 630–645 (16 px @2x), avatar `#eaddff` 647–708; in dark mode both are `#4f378b`. The tutor side is deliberately two-tone (avatar `secondaryContainer` `#e8def8` vs bubble `surfaceContainerHighest` `#e6e0e9`), so the right side reads as a single lavender blob while the left side has clear separation - an inconsistent, unintended look rather than a designed chip.

## Proposed

Widget-level: give the outgoing avatar a distinct container - mirror the tutor side with `secondaryContainer`/`onSecondaryContainer`, or use `primary` with an `onPrimary` person icon - or drop the avatar on student messages entirely (the sender label "You"/"Usted" already identifies them). Keep the bubble fill unchanged so message readability is untouched.

## Acceptance

- [ ] Phone 375px: sampled avatar-center color differs from the bubble fill in both light and dark (e.g. `#e8def8` vs `#eaddff`, `#4a4458` vs `#4f378b`), and the avatar remains a 32px circle vertically aligned to the bubble top
- [ ] Desktop 1200px+: same distinct avatar fill; bubble text contrast stays >= 4.5:1 (`onPrimaryContainer` on `primaryContainer`)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate `tutor_screen` goldens)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
