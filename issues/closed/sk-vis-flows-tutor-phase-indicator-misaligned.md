# Tutor phase badge is inset at half the screen padding, misaligned with the header and chat column

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (_buildPhaseIndicator, ~line 1157)
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (LessonProgressBar, ~line 37)

## Current
The phase row (school icon + "Teaching"/"Enseñanza") is padded with `ResponsiveUtils.screenPadding(context).horizontal / 2` (tutor_screen.dart line 1159), i.e. 6px at xs, 8px at sm, 12px at md, 16px at lg. Every sibling in the same column uses the full screen padding: the progress card content (`LessonProgressBar` uses `ResponsiveUtils.screenPadding`, 12/16/24/32) and the message list. In the 375px PNG the phase label starts visibly left of the topic title and stat chips; at 1200/1920 the offset grows to 16px, so the badge hangs left of the entire column above and below it.

## Proposed
Screen-level fix: drop the `/ 2` and use the full `ResponsiveUtils.screenPadding(context).horizontal` for the phase row so its left edge matches the progress card, stat chips and message bubbles. Keep `vertical: 2` (optionally add 4–6px top spacing so the label clears the divider under the progress card).

## Acceptance
- [ ] Phone 375px: phase icon's left edge aligns with the "Algebra" title and first stat chip (12px), not 6px.
- [ ] Desktop 1200px+: phase row is inset 32px, flush with the progress-card content and message-list padding.
- [ ] es locale ("Enseñanza") shows the same alignment; no clipping or overflow of the label in light or dark theme.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
