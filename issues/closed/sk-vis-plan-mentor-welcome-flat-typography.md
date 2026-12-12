# Mentor welcome bubble has flat typography: greeting, section header, bullets and closing question all render at the same body style

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_sendWelcomeMessage ~lines 202-221, content = `mentorWelcomeFull(mentorGreeting, mentorWelcomeBody)`)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (_buildContent ~lines 186-214, single `RichContentRenderer` at `bodyMedium`)
- lib/core/widgets/rich_content_renderer.dart (renders plain text plus math/diagrams only - no markdown emphasis)
- lib/l10n/app_en.arb / lib/l10n/app_es.arb (`mentorWelcomeBody` ~line 3087, `mentorWelcomeFull` ~line 5824)

## Current
The welcome bubble renders one string through a single `RichContentRenderer` with `bodyMedium`: "AI Mentor", then "I can help with:", five bullets, then "How can I help you today?" (es: "Mentor IA ... ¿Cómo puedo ayudarle hoy?"). All of it shares the same size, weight and colour - measured x-height of "can" is 15 px in both the greeting and the bullets at 1.0x. The two lines that carry the meaning (who is speaking, what to do next) are visually indistinguishable from the bullet list, so the bubble reads as one undifferentiated block in every mentor render.

## Proposed
Give the welcome bubble internal hierarchy. Widget-level change, mentor path only - do not touch chat bubbles for tutor/student messages:
- Prefer a dedicated welcome bubble (keyed off the `welcome` message id) or optional `heading`/`footer` parameters on `ChatBubble` over heuristic string splitting.
- Greeting: `titleSmall`/`titleMedium`, `FontWeight.w600`, `onSurface`.
- "I can help with:" line: `labelLarge`, `onSurfaceVariant`.
- Bullets: keep `bodyMedium`.
- Closing question: `titleSmall`, `w600`, `colorScheme.primary` (or `bodyMedium` italic).
- Keep the strings as they are (styling only) unless splitting `mentorWelcomeBody` into greeting/body/footer keys is preferred - then update both ARB files and run `flutter gen-l10n`.
- Do not change bubble width, padding, avatar or sender label.

## Acceptance
- [ ] Phone 375px: greeting and closing question are visually distinct from the bullet list (different size or weight) in `en` and `es`; no text is clipped and the bubble still wraps inside the screen padding
- [ ] Desktop 1200px+: same hierarchy inside the bubble; at text scale 2.0 no horizontal overflow is introduced (lines still wrap inside the bubble)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules; any ARB change in both `app_en.arb` and `app_es.arb`)
