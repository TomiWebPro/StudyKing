# Tutor speaker toggle is labelled "Voice Input", colliding with the microphone

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-090403-55663483/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-090403-55663483/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-090403-55663483/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-090403-55663483/tutor_screen_en_1200x2.0_light.png (1200px, text scale 2.0)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (AppBar `IconButton`, ~lines 914–925)
- lib/features/teaching/presentation/widgets/voice_bar.dart (mic `IconButton` and its Semantics, ~lines 196–205)
- lib/l10n/app_en.arb (`voiceInput` = "Voice Input", line 2311; no `voiceOutput*` key exists)

## Current
The AppBar speaker toggle (`Icons.volume_off` / `Icons.volume_up`) flips `_voiceOutputEnabled` and calls `enableVoiceOutput`, i.e. it controls speaking tutor replies aloud, but its tooltip is `l10n.voiceInput` ("Voice Input"). The composer microphone is also labelled `l10n.voiceInput`, so assistive tech hears two different controls with the identical name, and the speaker one is actively mislabelled. Nothing in the UI distinguishes "input by voice" from "output read aloud".

## Proposed
Widget-level + i18n change: add dedicated keys (e.g. `voiceOutputEnable` = "Read replies aloud" / "Leer respuestas en voz alta", `voiceOutputDisable` = "Stop reading replies" / "Dejar de leer respuestas") to `app_en.arb` and `app_es.arb`, and use them for the AppBar IconButton's tooltip (optionally also a `Semantics(toggled: …)` wrapper). Keep the microphone's "Voice Input"/"Entrada de voz" label unchanged.

## Acceptance
- [ ] Phone 375px: speaker toggle and microphone have distinct spoken names; speaker icon reflects on/off state, en and es
- [ ] Desktop 1200px+: same labels, no overflow of the tooltip text at text scale 2.0
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
