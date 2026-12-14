# Mastery chips encode their level only as a 9% tint, so the levels collapse together

Status: open
Shard: flows
Screenshots:
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261214-063017-15273ab8/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_1200_dark.png (1200px desktop, dark)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (PracticeScreen._buildMasteryChip, ~lines 1324-1331; chip call sites ~lines 1206-1246)
- lib/core/widgets/status_badge.dart (StatusBadge background/text, ~lines 23-56)
- lib/core/theme/app_theme.dart (colorScheme primary/tertiary/error, ~lines 436-500)

## Current

Each mastery chip is a `StatusBadge` with `foreground: onSurface` and
`background: color.withValues(alpha: 0.09)`, where `color` is the level color:
error for "developing", tertiary for "proficient", primary for "expert". The
label ink is identical for all three, so the only level signal is that 9%
wash. Compositing it over the scaffold surface gives nearly identical fills
for two of the three levels in both themes (approx. values):

- light: developing `#F1E6E5`, proficient `#EDE8E7`, expert `#E1ECE8`
- dark: developing `#26292C`, proficient `#252A29`, expert `#1A2E2E`

The developing/proficient pair differs by only a few RGB points, so the
color coding is effectively invisible - worst in dark mode - and all three
chips read as the same pale pill at 375px and 1200px. This is a source-level
compositing fact, not a fixture artefact.

## Proposed

Widget/screen-level: stop relying on a low-alpha fill as the only level
signal. Preferred: keep a neutral chip background and add a leading 8dp
filled dot (or the mastery icon) painted with the level color at full
opacity, with the label staying `onSurface`. Alternative: keep the hue-only
chip but raise the tint enough to survive both themes (e.g. 0.16 in light and
0.24 in dark) and verify the three fills remain distinct. Either way keep the
existing localized labels, chip height and wrap behavior, and re-check that
the label keeps >=4.5:1 contrast on the new background.

## Acceptance

- [ ] Phone 375px (en/es, light and dark): the three mastery chips are distinguishable from each other - each carries a full-opacity level indicator, or their fills differ by >=12/255 in at least one channel - and each label keeps >=4.5:1 contrast.
- [ ] Desktop 1200px+: same colors and chip heights; the chip row still wraps without overflow at 2.0x text scale.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
