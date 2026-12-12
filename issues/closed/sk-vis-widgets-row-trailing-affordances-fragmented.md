# Row trailing affordances mix chevrons, play icons, icon-button clusters and raw text

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_1200_light.png (1200px desktop)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, ~46; trailing play_arrow)
- lib/features/lessons/presentation/lesson_list_screen.dart (onTap, ~191; pushes AppRoutes.lessonDetail)
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard, ~47-52; directional chevron)
- lib/features/dashboard/presentation/widgets/next_up_card.dart (NextUpCard, ~139; directional chevron)
- lib/features/lessons/presentation/topic_list_screen.dart (TopicListScreen, ~87; directional chevron)
- lib/features/planner/presentation/widgets/daily_plan_card.dart (DailyPlanCard, ~128-170; two IconButtons or a TextButton)
- lib/features/planner/presentation/widgets/scheduled_lessons_section.dart (ScheduledLessonsSection, ~59-72; IconButton cluster)
- lib/features/mentor/presentation/mentor_screen.dart (MentorScreen weak-topic rows, ~1584-1591; raw accuracy Text)
- lib/features/practice/presentation/widgets/subject_practice_card.dart (SubjectPracticeCard, ~81-85; play_circle)

## Current
Rows with the same purpose end differently:
- Navigation: DashboardNavCard, NextUpCard and TopicListScreen end in a directional chevron, but LessonListItem ends in a filled play_arrow even though its onTap pushes AppRoutes.lessonDetail (lesson_list_screen.dart:191) - nothing is played.
- In-place actions: the planner topic row packs two 48dp IconButtons (schedule + tutor) into a 48dp-high ListTile, and ScheduledLessonsSection adds another IconButton cluster; elsewhere a row ends in one chevron or nothing.
- Metrics: mentor weak-topic rows end in a raw error-colored accuracy Text, dashboard weak areas use a percent Text plus an IconButton, and mastery uses KPI columns - the same "accuracy" value gets three different trailing treatments.
- Practice entry rows end in play_circle while practice mode tiles have no trailing at all (the whole tile is tappable).

At 375px the lesson-list rows therefore read as "start something now" while dashboard rows read as "open"; the same divergence persists at 1200px.

## Proposed
Adopt one trailing rule per intent and apply it across the cited widgets:
- Navigates to a screen -> directional chevron (`Icons.chevron_right`, mirrored in RTL): LessonListItem (replace play_arrow); keep DashboardNavCard/NextUpCard/TopicListScreen.
- Starts an activity immediately -> a single play affordance, only if the row does not navigate: keep on SubjectPracticeCard, remove from LessonListItem.
- Two or more row actions -> one primary IconButton plus `PopupMenuButton` overflow (planner topic row, ScheduledLessonsSection); never two bare IconButtons side by side.
- Metric-only trailing -> `StatusBadge` (foreground `colorScheme.error` for low accuracy, `primary` otherwise) instead of raw `Text` with a local TextStyle (MentorScreen weak-topic rows).

Widget-level scope only; no screen restructuring.

## Acceptance
- [ ] Phone 375px: every navigational row ends in a directional chevron; no row shows more than one trailing control unless it is an overflow menu; no raw metric Text trailing remains.
- [ ] Desktop 1200px+: same trailing vocabulary as phone, and chevrons stay correctly mirrored.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
