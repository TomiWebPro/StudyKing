# Tutor lesson progress: empty 0% track is painted with `colorScheme.outline` and reads as a full bar
Status: claimed by codex at 2026-12-12T19:12:47Z
Shard: flows
Screenshots:
- build/screenshots/20261212-134445-041751ab/tutor_screen_en_375_light.png (375px phone, light)
- build/screenshots/20261212-134445-041751ab/tutor_screen_es_1200_dark.png (1200px desktop, dark)
- build/screenshots/20261212-134445-041751ab/tutor_screen_en_1920_dark.png (1920px desktop, dark)
Source:
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (LessonProgressBar.build → LinearProgressIndicator, ~lines 96-111)
- lib/core/theme/app_theme.dart (ColorScheme outline/outlineVariant, ~lines 405-465)

## Current
At a fresh lesson (elapsed 0 of 45 min, "45 min remaining") the progress value is 0, so the only painted element is the 6dp full-width track. Measured from the 2x PNG: the entire band x=27-722 is a single flat rgb(100,123,118) - exactly `colorScheme.outline` (0xFF647B76) - on the light surfaceContainerLow rgb(238,244,240), i.e. a 4.06:1 contrast. In dark theme the same track is rgb(139,165,159) (`outline` 0xFF8BA59F) on rgb(23,38,40), 5.94:1. There is no `primary` fill anywhere in the band, yet visually the track is as strong as a text-weight bar spanning the whole width, so a 0% lesson looks like a completed progress bar. `outline` is also a border/text token, not a surface token, which is why the empty state is so heavy.

## Proposed
Use a low-emphasis surface token for the track instead of `outline`, e.g. `Theme.of(context).colorScheme.outlineVariant` or `surfaceContainerHighest` (optionally at reduced alpha), keeping the existing `primary`/`tertiary`/`error` value colors. This is a widget-level change in lesson_progress_bar.dart only; no layout or geometry change.

## Acceptance
- [ ] Phone 375px light+dark: at 0% the track contrast against the surrounding surface is ≤ 2:1 (reads as background, not as a filled bar); at 45/45 min the value fill is ≥ 3:1 against the track
- [ ] Desktop 1200px+ light+dark at 1.0x and 2.0x text scale: same colors and no geometry change
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (`lesson_progress_bar_test.dart` updated for the new track color)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules; percentage stays localized via `formatPercent`)
