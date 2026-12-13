# Spanish short composer hint "Pregunte" drops the object and reads as an incomplete sentence

Status: claimed by codex at 2026-12-12T19:13:33Z
Shard: plan
Screenshots:
- build/screenshots/20261212-111035-b3466b63/mentor_screen_es_375x1.5_light.png (375px phone, es, 1.5x text)
- build/screenshots/20261212-111035-b3466b63/mentor_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-111035-b3466b63/mentor_screen_en_375x1.5_light.png (375px phone, en reference)
Source:
- lib/l10n/app_es.arb (mentorShortHint, line 14)
- lib/features/mentor/presentation/mentor_screen.dart (MentorScreen, hint selection, ~lines 869-872)

## Current

At phone width (`isXs`) with text scale above 1.0, the mentor composer swaps its long placeholder for the short hint. In `en` it reads "Ask me" - an invitation with an object. In `es` it reads "Pregunte" - a bare formal imperative with no object, which reads as an incomplete sentence ("Ask..."). It is the only label on the field in that state, in both themes, at 1.5x and 2.0x (see the cited PNGs, bottom composer). This is not an overflow: the string is short and fits comfortably; the defect is the copy itself.

## Proposed

Change the Spanish short hint to a complete invitation in the same formal register the rest of the es copy uses (`askMentorAnything` is "Pregúntele a su mentor...", and the register issue settled on usted): set `mentorShortHint` to "Pregúnteme" in `app_es.arb`, then regenerate with `flutter gen-l10n`. If the product ever standardizes on tú, "Pregúntame" is the equivalent. Keep it about 10 characters so it still fits the 375px composer at 2.0x. String-level change only - no widget or layout change; English stays "Ask me".

## Acceptance

- [ ] Phone 375px at 1.5x/2.0x: es composer hint reads "Pregúnteme", fits on one line with no ellipsis or overflow; en unchanged ("Ask me")
- [ ] Desktop 1200px+: unchanged (the long hint "Pregúntele a su mentor..." is still used)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (i18n rules; arb source plus generated localizations regenerated)
