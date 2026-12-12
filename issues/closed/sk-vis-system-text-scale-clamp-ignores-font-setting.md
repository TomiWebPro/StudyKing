# Font-size setting below 16 is silently ignored by the global text-scale clamp

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375x2.0_light.png (375px phone, text scale 2.0 - the scale ceiling)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone, 1.0x reference)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200x2.0_light.png (1200px desktop, text scale 2.0)
Source:
- lib/main.dart (MaterialApp builder, ~lines 511-523)
- lib/features/settings/presentation/settings_screen.dart (_showFontSizeDialog Slider min 10 / max 30, ~lines 611-626)
- lib/core/constants/app_runtime_config.dart (UiConfig.minFontSize = 10, maxFontSize = 30, ~lines 10-11)

## Current
The app-wide builder computes:
`final totalScale = (systemTextScale * scaledFontSize).clamp(1.0, 2.0);`
with `scaledFontSize = settings.fontSize / 16`. The settings dialog offers 10-30 in
1px steps, but the floor clamp makes every advertised value below 16 a no-op:
at system scale 1.0, font sizes 10-15 all render at exactly the same 1.0 scale
(0.625-0.9375 raised to 1.0) - 6 of the 21 slider stops change nothing. The
ceiling has the same problem from the other side: at system scale 2.0, sizes
16-30 all render at 2.0 - 15 of 21 stops change nothing. The floor also discards
a deliberately reduced system text scale (<1.0), and
`MediaQuery.textScalerOf(context).scale(1.0)` flattens the platform's scaler
(e.g. Android 14 non-linear font scaling) into one linear factor. The setting
UI shows the chosen number, so the user believes a change happened.

## Proposed
System-level (main.dart builder + settings range):
- Stop clamping the user's own setting away: combine the two preferences
  without a 1.0 floor, e.g. clamp only the platform factor
  (`TextScaler.clamp(minScaleFactor: 0.8, maxScaleFactor: 2.0)`) and multiply by
  `fontSize / 16`, or clamp the final scale to `[0.625, 2.0]` so the advertised
  10-30 range is fully effective.
- If sizes below 16 or combined scales above 2.0 are intentionally
  unsupported, narrow the slider (and UiConfig) to the effective range instead
  of silently ignoring it, and document the cap in the dialog subtitle.
- Prefer `TextScaler.clamp` over rebuilding a linear scaler so non-linear
  platform scaling is preserved.

## Acceptance
- [ ] Phone 375px: with system scale 1.0, font size 10 and font size 16 produce different text heights in a golden/widget test (or the slider no longer offers 10-15)
- [ ] Desktop 1200px+: with system scale 2.0, font sizes 16 and 30 produce different results, or the cap is enforced and explained in the settings UI
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
