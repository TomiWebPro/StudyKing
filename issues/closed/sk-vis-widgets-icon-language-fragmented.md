# Icon language mixes filled/outlined/rounded variants and a 12-step size scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (retry: `Icons.replay` ~line 756 vs `Icons.refresh` ~lines 948, 1221, 1284)
- lib/features/planner/presentation/widgets/adherence_banner.dart (`Icons.replay` ~lines 63, 114 vs `Icons.refresh` ~lines 72, 138)
- lib/features/planner/presentation/widgets/daily_plans_section.dart (`Icons.replay` ~line 100 vs `Icons.refresh` ~line 124)
- lib/features/planner/presentation/planner_screen.dart (`Icons.replay` ~lines 320, 445 vs `Icons.refresh` ~line 329)
- lib/features/dashboard/presentation/widgets/weak_areas_card.dart (`Icons.warning_amber` ~line 57) vs lib/features/dashboard/presentation/widgets/mastery_progress_card.dart (`Icons.warning_amber_rounded` ~line 134) and lib/features/dashboard/presentation/widgets/absence_banner.dart (~lines 23, 28)
- lib/features/dashboard/presentation/widgets/next_up_card.dart (`Icons.check_circle` ~line 51) vs lib/features/practice/presentation/widgets/practice_feedback_widget.dart (`Icons.check_circle_outline` ~line 36) and lib/features/practice/presentation/widgets/weak_areas_sheet.dart (~line 95)
- lib/features/dashboard/presentation/dashboard_screen.dart (`Icons.quiz` ~line 680) vs lib/features/practice/presentation/screens/practice_screen.dart (`Icons.quiz_outlined` ~line 1289)
- lib/features/dashboard/presentation/widgets/due_reviews_card.dart (icon size 8, ~line 65), lib/features/dashboard/presentation/widgets/mastery_progress_card.dart (size 14, ~line 136), lib/core/widgets/section_header.dart (size 20, ~line 21), lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (size 32, ~line 35), lib/core/widgets/error_retry_widget.dart (size 64, ~line 26), lib/core/widgets/splash_screen.dart (size 96, ~line 21)

## Current
The same concept is drawn with different glyph families, sometimes inside one file. Retry is `Icons.replay` in the tutor header (`tutor_screen.dart:756`) but `Icons.refresh` in the tutor retry actions (`:948`, `:1221`, `:1284`); the planner adherence banner and daily-plans section mix `replay` and `refresh` the same way. Warning is `warning_amber` in `weak_areas_card.dart:57` but `warning_amber_rounded` in `mastery_progress_card.dart:134` and both branches of `absence_banner.dart`. Success is `check_circle` in `next_up_card.dart:51` but `check_circle_outline` in `practice_feedback_widget.dart:36`. Quiz is `Icons.quiz` on the dashboard but `Icons.quiz_outlined` in practice and lesson detail. Sizes are equally ad hoc: measured `Icon(size:)` values in these trees are 8, 12, 14, 16, 18, 20, 24, 28, 32, 48, 64 and 96, so a due-review dot, a card meta icon and an app-bar action can differ by 2-3x without a documented rule.

## Proposed
Widget-level: add one shared icon scale (e.g. `lib/core/theme/app_icon_size.dart` with `xs=12, sm=16, md=20, lg=24, xl=32, display=48, hero=64`) and one canonical glyph per concept: `Icons.refresh` for retry/refresh, `Icons.check_circle_outline` for success, `Icons.warning_amber_rounded` for warning, `Icons.quiz_outlined` for quiz, `Icons.error_outline` for errors. Replace the mixed call sites listed above and reserve `size:` literals for the scale entries (the responsive empty-state icon stays on `ResponsiveUtils.emptyStateIconSize`). Keep semantic colors unchanged.

## Acceptance
- [ ] Phone 375px: retry/refresh is the same glyph in tutor, adherence banner, daily plans and planner app bar; warning, success and quiz glyphs are identical across dashboard, practice, lessons and mentor
- [ ] Desktop 1200px+: every icon uses a value from the shared scale (grep shows no stray `size:` literals in the touched widgets); icon size does not change with breakpoint except the documented responsive empty-state icon
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
