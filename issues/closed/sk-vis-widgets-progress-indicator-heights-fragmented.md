# Linear progress indicators use five heights and three corner treatments

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-093258-cc0b33e4/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-093258-cc0b33e4/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (default `LinearProgressIndicator()`, ~line 1043)
- lib/features/mentor/presentation/widgets/reported_feedback_panel.dart (minHeight 4, unclipped, ~line 58)
- lib/features/dashboard/presentation/widgets/topic_breakdown_card.dart (radius 2, minHeight 4, ~lines 157-161)
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (radius 4, minHeight 6, ~lines 79-83)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (radius 4, minHeight 6, ~lines 234-237)
- lib/features/planner/presentation/widgets/syllabus_progress_card.dart (radius 4, minHeight 6, ~lines 149-153)
- lib/features/mentor/presentation/mentor_screen.dart (radius 4, minHeight 8, ~lines 1365-1369)
- lib/features/dashboard/presentation/widgets/mastery_progress_card.dart (radius 4, minHeight 8, ~lines 159-163)
- lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart (minHeight 8, ~line 86)
- lib/features/planner/presentation/widgets/roadmap_card.dart (minHeight 8, ~line 125)
- lib/features/planner/presentation/widgets/progress_overlay_widget.dart (radius 4, minHeight 10, ~lines 89-93)

## Current
The same visual component ("progress towards a goal") renders at five different heights across the app: 4px unclipped (practice top bar, inline loading bars), 4px with radius 2 (topic breakdown), 6px with radius 4 (tutor header, chat bubble, syllabus progress), 8px with radius 4 (mentor accuracy, mastery, syllabus breakdown, roadmap) and 10px with radius 4 (planner progress overlay). Corner treatment also splits: most are wrapped in `ClipRRect`, but the practice and feedback-panel bars are square. The same progress element therefore reads as a hairline on one screen and a thick bar on the next.

## Proposed
Create a shared `AppProgressBar` widget (or a `ProgressIndicatorTheme` plus a thin wrapper) with two documented variants: `thin` (4px, fully rounded, for inline/dense use) and `regular` (6px, fully rounded, default). Replace every direct `LinearProgressIndicator` call listed above, keeping color semantics (primary/tertiary/error) as parameters. Widget-level scope.

## Acceptance
- [ ] Phone 375px: dashboard, planner, mentor, practice and tutor progress bars match the chosen variant height and rounding; no square-cornered bar remains.
- [ ] Desktop 1200px+: same variants at the same heights (progress height does not change with breakpoint).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
