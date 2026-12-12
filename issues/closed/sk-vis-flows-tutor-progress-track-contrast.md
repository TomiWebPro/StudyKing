# Tutor progress track nearly invisible against header card
Status: claimed by codex-study at 2026-12-12T10:38:17Z
Shard: flows
Screenshots:
- build/screenshots/20261212-070141-6dd2d043/tutor_screen_en_375_light.png (375px phone, light)
- build/screenshots/20261212-070141-6dd2d043/tutor_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-070141-6dd2d043/tutor_screen_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (LessonProgressBar, LinearProgressIndicator ~lines 96-113; header Container ~lines 41-48)
- lib/core/theme/app_theme.dart (regularProgressHeight = 6 ~line 100; progressTheme ~lines 151-152)

## Current
The 6 dp progress track is `colorScheme.surfaceContainerHighest` (#E7E0E8 light) on the header card's `surfaceContainerLow` (#F8F1FA light) — measured **1.17:1** contrast in light and ≈**1.4:1** in dark (#37343A on #1D1B20). At session start progress is 0.0, so the track is the only visible part of the bar and it effectively disappears. WCAG 2.2 §1.4.11 requires ≥3:1 for non-text UI that conveys state.

## Proposed
Increase track separation in `LessonProgressBar`: use `colorScheme.outlineVariant` (or `outline`) as `backgroundColor`, or keep `surfaceContainerHighest` and add a 1 px outline. Widget-level change only. Must hold for both light and dark themes.

## Acceptance
- [ ] Phone 375px: at 0% progress the track is clearly visible in light and dark; measured contrast ≥3:1 against the header card
- [ ] Desktop 1200px+: same contrast holds; no layout shift (track stays 6 dp tall at full content width)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (use theme color roles, no hardcoded colors)
