# Tutor composer hint flips from "Message" to "Chat" when text scale grows

Status: claimed by codex at 2026-12-12T19:13:38Z
Shard: flows
Screenshots:
- build/screenshots/20261212-111035-b3466b63/tutor_screen_en_375_light.png (375px phone, 1.0x: "Message")
- build/screenshots/20261212-111035-b3466b63/tutor_screen_en_375x2.0_light.png (375px phone, 2.0x: "Chat")
- build/screenshots/20261212-111035-b3466b63/tutor_screen_es_375_light.png (375px phone, es, 1.0x: "Mensaje")
- build/screenshots/20261212-111035-b3466b63/tutor_screen_es_375x2.0_light.png (375px phone, es, 2.0x: "Chat")
Source:
- lib/features/teaching/presentation/tutor_screen.dart (ConversationInput.hintText nested ternary, ~lines 1002-1006)
- lib/l10n/app_en.arb (tutorComposerHintCompact "Chat", tutorComposerHintShort "Message")
- lib/l10n/app_es.arb (tutorComposerHintCompact "Chat", tutorComposerHintShort "Mensaje")

## Current

On xs widths the empty-composer hint is chosen by a nested ternary: if `textScaler.scale(16) > 20` it shows `tutorComposerHintCompact` ("Chat"), otherwise `tutorComposerHintShort` ("Message"/"Mensaje"). So merely enlarging the system font from 1.0x to 1.5x changes the field's label from a field noun to a screen noun. "Chat" describes the whole screen, not what the input does, and the user sees the hint change under them when they adjust text size.

## Proposed

Keep one field-noun hint on xs for every text scale, e.g. keep "Message"/"Mensaje" and let the existing single-line ellipsis handle large text, or introduce a shorter field hint such as "Type…"/"Escribe…" if length is the concern. Remove the `tutorComposerHintCompact` ("Chat") branch. Widget-level change plus ARB cleanup in en and es.

## Acceptance

- [ ] Phone 375px at 1.0x, 1.5x and 2.0x: the hint is the same field-oriented string in en and es; no clipping or overflow
- [ ] Desktop 1200px+: unchanged ("Type your message..."/"Escriba su mensaje...")
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass; unused ARB keys removed
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
