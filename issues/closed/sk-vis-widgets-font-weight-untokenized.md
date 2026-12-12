# Font weights are patched per call site, so one text role renders at four weights

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone; Next Up vs Weak Areas card titles)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone; roadmap rows and pace card)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone; practice mode options and subject cards)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone; report section headers)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop; bubble title vs progress header)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone; row title vs StatusBadge)
Source:
- lib/core/theme/app_theme.dart (createTextTheme, ~lines 8-26: only fontSize/height are defined, no fontWeight)
- lib/features/dashboard/presentation/widgets/next_up_card.dart (titleMedium + FontWeight.bold, ~line 79)
- lib/features/dashboard/presentation/widgets/weak_areas_card.dart (titleMedium with no weight override, ~line 61)
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (titleMedium + FontWeight.w600, ~line 51)
- lib/features/planner/presentation/widgets/pace_adjustment_card.dart (titleMedium + FontWeight.bold, ~line 80)
- lib/features/practice/presentation/widgets/practice_mode_option.dart (titleMedium + FontWeight.w600, ~line 46)
- lib/features/practice/presentation/widgets/practice_session_question_card.dart (titleMedium + FontWeight.w500, ~line 202)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (titleMedium + FontWeight.bold, ~line 259; FontWeight.w600, ~line 89)
- lib/features/lessons/presentation/widgets/lesson_block_card.dart (titleSmall + FontWeight.w600, ~line 189)
- lib/core/widgets/stat_tile.dart (AppTheme.kpiStyle -> titleLarge + FontWeight.bold, ~line 33)

## Current
`AppTheme.createTextTheme` defines a size and a line height for every role but never a weight, so the weight of each role is whatever Flutter's default Typography supplies and every call site patches it locally. The result is that the *same* role renders differently from screen to screen: `titleMedium` is `FontWeight.bold` on the dashboard Next Up card, `w600` on planner roadmap rows and practice mode options, `w500` on the practice question prompt, and unweighted on the Weak Areas card and the shared `SectionHeader`. `titleSmall` is `w600` in lesson block cards and mentor report headers, `bold` in practice performance metrics, and unweighted elsewhere. Value/emphasis text is equally split (`bold` in `kpiStyle` and the pace card, `w600` in chat headings, `w500` in Next Up subtitles). In feature presentation code there are 229 literal `FontWeight` occurrences on 223 lines (111 bold, 86 w600, 26 w500, 6 normal), so two cards sitting next to each other in the same scroll view can disagree about how strong a title is, and the emphasis ladder is decided per widget rather than once.

## Proposed
Theme-level: assign weights by role inside `createTextTheme` (e.g. display/headline `w700`, title `w600`, body `w400`, label `w500`) and document the ladder in a comment table next to the size ratios. Add one documented emphasis helper for the few legitimate exceptions (`kpiStyle` stays `bold`, destructive actions), then remove the literal `fontWeight:` overrides from feature widgets. Do not change font sizes, colors or layout - only which weight each role carries - so the golden diffs stay reviewable.

## Acceptance
- [ ] Phone 375px: adjacent dashboard card titles (Next Up vs Weak Areas), planner roadmap rows vs pace card, and practice mode option vs subject card all render at one title weight; no `fontWeight:` literal remains in `lib/features/*/presentation` outside the theme and the emphasis helper
- [ ] Desktop 1200px+: the same ladder holds; KPI values remain the visually strongest text, above section headers
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
