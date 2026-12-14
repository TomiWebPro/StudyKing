# Card inner padding bypasses the responsive token on tablet/desktop

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-090507-62c22228/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-090507-62c22228/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-090507-62c22228/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-090507-62c22228/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/utils/responsive.dart (ResponsiveUtils.cardPadding / verticalSpacing, ~lines 133-145 and 175-187 - 12dp at xs, 16dp at sm, 20dp at md/lg)
- lib/features/planner/presentation/widgets/subject_progress_tabs.dart (subject goal Card, ~lines 51-53 - `EdgeInsets.all(12)`, `margin: bottom 8`)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (first-practice banner Card, ~line 78 - `EdgeInsets.all(12)`)
- lib/features/mentor/presentation/mentor_screen.dart (_buildRescheduleSection Card, ~line 1177 - `EdgeInsets.all(12)`)
- lib/features/dashboard/presentation/widgets/export_section.dart (export tile Container, ~line 152 - `EdgeInsets.all(12)`)
- lib/features/planner/presentation/widgets/multi_syllabus_input.dart (~line 95), lib/features/practice/presentation/screens/practice_results_screen.dart (~line 149), lib/features/mentor/presentation/widgets/reported_feedback_panel.dart (~line 33), lib/features/dashboard/presentation/screens/topic_detail_screen.dart (~line 298)

## Current

At 375 every card is dense anyway, so the hardcoded 12dp is invisible. But `ResponsiveUtils.cardPadding` deliberately grows the card inset to 16dp at sm (600-839) and 20dp at md/lg (840+), while these cards keep `EdgeInsets.all(12)` and, where they set one, an 8dp bottom margin instead of the 12/16/20dp `verticalSpacing`. At 1200 the same screens therefore mix 20dp-inset cards (PlanSummaryCard, DailyPlanCard, RoadmapCard, practice session cards, mentor main cards - all via `cardPadding`) with 12dp-inset cards (subject progress cards, practice banner/mode grid, mentor reschedule card, dashboard export tiles): an 8dp-per-side difference inside one breakpoint, plus an 8dp vs 20dp gap between stacked cards. The token exists and is documented; these sites just bypass it.

## Proposed

Widget-level (no redesign): replace the hardcoded `EdgeInsets.all(12)` paddings with `ResponsiveUtils.cardPadding(context)` and the `margin: EdgeInsets.only(bottom: 8)` with `ResponsiveUtils.verticalSpacing(context)` (or move these cards onto the existing shared card wrapper that already applies the token). Keep the internal content, colors and layout unchanged. At 375 nothing changes; from 600dp up the card rhythm becomes uniform across Dashboard, Practice, Planner and Mentor.

## Acceptance

- [ ] Phone 375px: no visual change (card insets stay 12dp, stack gap 8dp)
- [ ] Desktop 1200px+: every card on the affected screens uses the 20dp card inset and 20dp vertical gap; no top-level card uses a literal 12dp inset
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
