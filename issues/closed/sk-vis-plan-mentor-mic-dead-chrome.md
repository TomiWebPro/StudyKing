# Mentor composer shows a permanently disabled mic with a wrong tooltip

Status: claimed by codex-vis-fixes at 2026-12-12T01:49:03Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_dark.png (1200px desktop, dark)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildVoiceButton ~699-737, used as `leading:` ~888)
- lib/core/services/voice_service.dart (platform gate `_isPlatformSupported` ~44-65)

## Current

The mentor composer always renders a microphone `IconButton` to the left of the input. On platforms without speech support (Linux/Windows - every golden capture), `VoiceService.isAvailable` is false, so the icon is permanently disabled (measured `#A8A3AA` on light, `#646068` on dark) and its tooltip is `micPermissionDenied` ("microphone permission denied"). That message is wrong for the actual cause: nothing asked for permission - the platform simply has no speech engine. It is dead chrome in every mentor render, and because the button uses `ref.read(voiceServiceProvider)` it never rebuilds when availability or listening state changes.

## Proposed

When `!voiceService.isAvailable`, return `const SizedBox.shrink()` (and skip the leading gap) so the composer shows only the input and send button; keep the mic on Android/iOS/macOS. If the icon should stay for discoverability, render it disabled with a neutral tooltip ("Voice input isn't available on this device") instead of `micPermissionDenied`, and switch to `ref.watch(voiceServiceProvider)` so the icon reflects the listening state. Scope: widget-level (mentor composer) plus one l10n string.

## Acceptance

- [ ] Phone 375px: Linux golden shows no dead mic (or a neutral disabled state, never "microphone permission denied")
- [ ] Desktop 1200px+: same in light and dark, `en` and `es`
- [ ] On a supported platform the mic is still shown and reflects listening state
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
