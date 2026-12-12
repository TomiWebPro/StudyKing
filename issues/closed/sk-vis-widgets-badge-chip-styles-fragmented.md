# Badge and chip styles are fragmented across screens

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/planner_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-073342-284d9552/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/theme/app_theme.dart (no `chipTheme` in `_baseTheme`, ~line 48)
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (hand-rolled `_reviewChip` / `_statusChip`, ~lines 70–116)
- lib/features/planner/presentation/widgets/daily_plan_card.dart (hand-rolled badges next to a Material `Chip`, ~lines 75–101)
- lib/features/planner/presentation/widgets/plan_summary_card.dart (`buildSummaryChip`, ~lines 18–36)
- lib/features/dashboard/presentation/widgets/badges_card.dart (Material `Chip`, ~line 58)
- lib/features/mentor/presentation/mentor_screen.dart (`_buildFeatureChip`, ~line 1013)

## Current
The app has no chip theme, so Material `Chip`/`ChoiceChip`/`ActionChip` render with Flutter's
defaults while several screens hand-roll their own pill badges with different numbers:
the lesson-list badges use radius 12 with 8×2 padding and a hard-coded 11px label, the
practice-mastery badge uses the same radius/padding with `labelSmall` + `w600` and a 0.15 alpha
fill, the planner day badges use radius 12 with 8×2 padding and `labelSmall`, the planner
summary pills use radius 16 with 12×6 padding and a default-size value, and the dashboard/mentor chips
use Material defaults (stadium shape, default padding and 14px label). In `DailyPlanCard` a
rest-day Material `Chip` sits in the same row as the hand-rolled "today"/"missed" pills, so
corner radius, height and label size visibly jump between neighbouring badges. The same badge
also changes height when the label grows in `es` (see `planner_screen_es_375_light.png`).

## Proposed
Normalize badges to one token set, widget-level plus theme-level:
1. Add a `chipTheme` to `AppTheme._baseTheme` (`ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), labelStyle: textTheme.labelSmall, padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2), materialTapTargetSize: MaterialTapTargetSize.shrinkWrap)`) so Material chips stop using stadium defaults.
2. Add a shared `StatusBadge` widget under `lib/core/widgets/` (radius 8, padding 8×2, `labelSmall`, optional leading icon at 12px, semantic label) and replace the hand-rolled containers in `lesson_list_item.dart`, `daily_plan_card.dart`, `plan_summary_card.dart` and `practice_screen.dart` (`_buildMasteryChip`).
3. Keep 8px as the badge/control radius (matching buttons and inputs); reserve 12px for card surfaces. Do not wrap badges in their own Material elevation.

## Acceptance
- [ ] Phone 375px: every badge on dashboard, lesson list, planner and mentor has the same corner radius, height and label size in `en` and `es`; the rest-day chip in `DailyPlanCard` matches its neighbouring pills
- [ ] Desktop 1200px+: same badge metrics, no clipping/overflow of longer `es` labels
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
