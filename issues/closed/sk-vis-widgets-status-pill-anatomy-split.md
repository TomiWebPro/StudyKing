# Status pills and badges use five different shapes

Status: claimed by codex-study at 2026-12-12T10:38:21Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-085033-dcb2941b/practice_screen_en_375_light.png (375px phone; due-count badge and mastery chips)
- build/screenshots/20261212-085033-dcb2941b/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-085033-dcb2941b/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/planner_roadmaps_en_375_light.png (375px phone; roadmap status pills)
- build/screenshots/20261212-085033-dcb2941b/mentor_screen_en_375_light.png (375px phone; feature chips)
- build/screenshots/20261212-085033-dcb2941b/tutor_screen_en_375_light.png (375px phone; stat chips)
Source:
- lib/core/widgets/status_badge.dart (StatusBadge, ~25-46)
- lib/features/planner/presentation/widgets/progress_overlay_widget.dart (percent pill, ~81-99)
- lib/features/planner/presentation/widgets/roadmap_card.dart (status pill, ~65-82)
- lib/features/practice/presentation/widgets/practice_mode_card.dart (due-count badge, ~92-111)
- lib/features/teaching/presentation/tutor_screen.dart (_statChip, ~827-859)
- lib/features/mentor/presentation/mentor_screen.dart (_buildFeatureChip, ~1033-1051)
- lib/core/theme/app_theme.dart (chipTheme, ~141-149)

## Current
The same semantic element - a small status/count pill - has five different anatomies. The shared `StatusBadge` is radius 8 / padding 8x2 / `labelSmall` / 12px icon. One-offs render at radius 16 / padding 12x6 / emphasis weight (planner progress percent), radius 12 / padding 8x4 / `labelMedium` (planner roadmap status and practice due count), radius 12 / padding 8x4 / 16px icon (tutor stat chip), and Material `ActionChip` with the global chipTheme radius 8 (mentor feature chips). Radius, padding, label style and icon size all disagree, and the shared widget is the least used of the five.

## Proposed
Extend `StatusBadge` with a small variant set (e.g. `default` and `emphasis`, plus optional leading icon) that encodes radius, padding and label style once, then replace the one-off `Container`/`Text` pills in planner, practice, tutor and mentor with those variants. Keep `ActionChip` only where an actual tappable action is intended. Scope: shared widget + call sites.

## Acceptance
- [ ] Phone 375px: every status/count pill on practice, planner, mentor and tutor uses `StatusBadge` with at most two variants that share one radius scale and padding scale.
- [ ] Desktop 1200px+: same anatomy at 1200 with no size regressions; long `es` labels ellipsize instead of overflowing.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
