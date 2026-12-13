# Mentor shows two stacked onboarding prompts on first open (suggested-action card above the welcome message)

Status: claimed by codex-dec13 at 2026-12-13T00:14:16Z
Shard: plan
Screenshots:
- build/screenshots/20261212-225006-bb71af13/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-225006-bb71af13/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-225006-bb71af13/mentor_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261212-225006-bb71af13/mentor_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-225006-bb71af13/mentor_empty_en_375_light.png (375px phone, reference: welcome-only state without the card)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (build: `if (_suggestedAction != null) _buildSuggestedActionCard(l10n)`, ~lines 806-809)
- lib/features/mentor/presentation/mentor_screen.dart (_buildSuggestedActionCard, ~lines 998-1031)
- lib/features/mentor/presentation/mentor_screen.dart (_loadSuggestedAction, ~lines 259-279)

## Current
On first open the mentor screen stacks two invitations to the same actions. The dismissible
secondaryContainer card at the top says "You're doing well! Would you like to review your progress,
schedule a new lesson, or practice some questions?" and immediately below it the welcome block
("I can help with: … How can I help you today?") lists the same capabilities (progress, scheduling,
topics). In `mentor_empty_en_375_light.png` (no suggested action from the fake) only the welcome is
shown, which reads as one clean onboarding prompt; in `mentor_screen_*` both are rendered at once.
The squeeze is worst at 2.0x text on 375px: the card grows to roughly the top half of the viewport
(the matching measurement in the closed issue sk-vis-plan-mentor-suggested-action-mid-card-at-large-text
was y 69-426dp of an 812dp viewport), so a user who has not typed anything yet sees a half-screen
suggestion card plus a partly hidden welcome before reaching the composer.

## Proposed
Show only one onboarding prompt on first open. Widget/screen-level change in `mentor_screen.dart`:
suppress the suggested-action card until the student has actually engaged - e.g. render it only when
`_messages` contains at least one `MessageRole.student` message (or once the welcome has been
dismissed) instead of unconditionally whenever `_suggestedAction != null`. Alternatively fold the
suggestion into the welcome content (one card that offers the three starter actions) and drop the
separate card. Keep the existing card styling and the dismiss behaviour for the engaged-conversation
case. Update the mentor goldens so the first-open state matches `mentor_empty_*` plus the welcome
message.

## Acceptance
- [ ] Phone 375px (1.0x and 2.0x, en and es): on first open exactly one onboarding prompt is visible; the composer is reachable without scrolling and nothing overflows.
- [ ] Desktop 1200px+ (1.0x and 2.0x): same single prompt; the suggested-action card still appears once the student has sent a message.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
