# Phone composer squeezes text field to ~142 dp
Status: claimed by codex-study at 2026-12-12T10:38:17Z
Shard: flows
Screenshots:
- build/screenshots/20261212-070141-6dd2d043/tutor_screen_en_375_light.png (375px phone, light)
- build/screenshots/20261212-070141-6dd2d043/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261212-070141-6dd2d043/tutor_screen_en_375x2.0_light.png (375px @2x, light)
- build/screenshots/20261212-070141-6dd2d043/tutor_screen_en_1200_light.png (1200px desktop comparison)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (ConversationInput leading: VoiceBar + image + draw IconButtons, ~lines 1047-1086)
- lib/core/widgets/conversation_input.dart (Row with Expanded TextField, ~lines 163-210)
- lib/features/teaching/presentation/widgets/voice_bar.dart (VoiceBar idle = single IconButton, ~lines 195-206)

## Current
At 375 px the composer row is 351 dp wide (12 dp screen padding). The leading cluster is three 48 dp IconButtons (voice, image, draw) = 144 dp, plus two 8 dp gaps plus the 48 dp send button, so the TextField outline is only ~**142 dp** wide (measured x=329..612 physical @2x → 141.5 dp), about 38% of the screen. The hint has to fall back to the short "Message"/"Chat" variant (`tutorComposerHintShort`) and typed input is a one-line sliver. The same field is ~750 dp at 1200 px.

## Proposed
On xs (phone), collapse the secondary attachments (image, draw) into one overflow menu (`PopupMenuButton`/`MenuAnchor`), keeping voice + overflow + send, which gives the field ≥190 dp. Alternative: place the attachment buttons on a row above the field. Keep every action at ≥48 dp tap target with tooltip/semantics.

## Acceptance
- [ ] Phone 375px: TextField ≥190 dp wide in en and es; every action keeps its tooltip/semantics
- [ ] Desktop 1200px+: leading actions remain individually visible (no regression)
- [ ] No overflow exceptions at 375 px with text scale 2.0
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (new menu labels via l10n, no hardcoded strings)
