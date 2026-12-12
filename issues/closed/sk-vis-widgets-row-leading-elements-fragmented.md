# Row leading elements use six container treatments and seven sizes

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, ~32; bare ListTile leading Icon, 24)
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard, ~35; bare Icon, 32)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble, ~161-177; CircleAvatar radius 16, icon 18)
- lib/features/planner/presentation/widgets/daily_plan_card.dart (DailyPlanCard, ~55-69 and ~112-114; CircleAvatar radius 14, nested leading Icon 18)
- lib/features/practice/presentation/widgets/subject_practice_card.dart (SubjectPracticeCard, ~34-42; 48/56 rounded-square container, icon 32)
- lib/features/practice/presentation/widgets/practice_mode_card.dart (PracticeModeCard, ~53-59; bare Icon 32 inside a tinted card)
- lib/features/planner/presentation/widgets/subject_progress_tabs.dart (SubjectProgressTabs, ~57; default CircleAvatar, 40)
- lib/features/practice/presentation/widgets/mistake_review_widget.dart (MistakeReviewWidget, ~179; CircleAvatar radius 14)

## Current
The leading slot of a row/card has no single anatomy across the six golden screens:
- Lesson list rows: bare 24dp status glyph, no container (lesson_list_en_375_light.png).
- Dashboard navigation card: bare 32dp glyph, no container (dashboard_nav_card_en_375_light.png).
- Tutor/mentor chat rows: 32dp circular avatar with an 18dp glyph inside (tutor_screen_en_375_light.png).
- Planner day rows: 28dp circular day-number avatar, while the topic rows nested directly below use a bare 18dp glyph (planner_screen_en_375_light.png).
- Practice mode tiles: bare 32dp glyph on a tinted card, while subject cards in the same tab put the same 32dp glyph inside a 48dp (56dp at >=768) rounded-square container (practice_screen_en_375_light.png vs practice_screen_en_1200_light.png).
- Entity rows in sheets/tabs (subject progress, subject/source pickers): default CircleAvatar (40dp) with the default 24dp glyph.

So the same slot varies from 18 to 32dp for a bare glyph, and from 28 to 40dp for a circular avatar, with a rounded-square container appearing on only one card type. On the 375px practice PNG the subject-card leading block is visibly about twice the lesson-list leading glyph; at 1200px it grows to 56dp while chat avatars stay 32dp.

## Proposed
Add one shared leading widget (e.g. `lib/core/widgets/row_leading.dart`) with exactly three variants and migrate the cited call sites:
- `RowLeading.icon`: 24dp glyph, no container, `colorScheme.primary` (navigation/document rows: LessonListItem, planner topic rows, scheduled lessons).
- `RowLeading.avatar`: CircleAvatar, 32dp compact (chat bubbles) / 40dp standard (ListTile entity rows), glyph 18/20, subject or persona color at 0.12 alpha (ChatBubble, DailyPlanCard day marker, SubjectProgressTabs, MistakeReviewWidget, picker sheets).
- `RowLeading.tile`: 48dp rounded-square (radius 12), glyph 24, subject color at 0.1 alpha; 56dp only at >=768px (SubjectPracticeCard, PracticeModeCard).

Remove the ad-hoc 14/16/18/20/28/32 values used as leading-container radii or glyph sizes in these widgets. Widget-level scope only; no screen layout changes.

## Acceptance
- [ ] Phone 375px: every leading element in the six golden screens matches one of the three RowLeading variants; no CircleAvatar radius other than 16/20 and no bare leading glyph other than 24dp.
- [ ] Desktop 1200px+: only `RowLeading.tile` grows (48 -> 56); avatars stay 32/40 and bare glyphs stay 24.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
