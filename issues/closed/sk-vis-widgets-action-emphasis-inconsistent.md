# Primary actions use three different button treatments

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-082706-0982fdc9/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-082706-0982fdc9/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (Generate Plan, ElevatedButton.icon, ~line 453)
- lib/features/mentor/presentation/mentor_screen.dart (Cancel OutlinedButton.icon ~line 864, Retry FilledButton.icon ~line 870)
- lib/features/practice/presentation/screens/practice_screen.dart (_buildFloatingActionButton, ~lines 951-1014)
- lib/core/theme/app_theme.dart (FAB theme, ~lines 109-116)
- lib/features/practice/presentation/widgets/practice_empty_state.dart (FilledButton.icon ~line 49, OutlinedButton.icon ~line 60)
- lib/features/lessons/presentation/lesson_list_screen.dart (Start AI tutoring, ElevatedButton.icon, ~line 147)
- lib/features/planner/presentation/planner_screen.dart (Create study plan, FilledButton.icon, ~line 363)

## Current
The same "primary action" role renders as `ElevatedButton` (planner Generate Plan, lesson-list empty state), `FilledButton` (mentor Retry, planner Create study plan) and an extended FAB (practice). On the 375px goldens the planner's Generate Plan is a tonal button while the mentor's Retry is solid primary, and the practice FAB is a solid primary pill stretched with `SizedBox(width: constraints.maxWidth - 64)`; measured on the 1200px golden it spans 1136 of 1200 logical px instead of hugging its label. The FAB also overrides the theme's `primaryContainer`/`onPrimaryContainer` colors with `colorScheme.primary` at lines 965/973/994/1002.

## Proposed
Widget-level: define one emphasis scale and apply it everywhere - primary = `FilledButton`, secondary = `OutlinedButton`, tertiary = `TextButton`; keep `ElevatedButton` only for actions that need tonal contrast on a card surface and document that case. For the practice action, either keep a standard extended FAB that hugs its content and uses the FAB theme colors (drop the `SizedBox` width and `backgroundColor` overrides), or replace it with a full-width `FilledButton` bar inside the body padding and remove the FAB. Do not change the dialogs' wording or flows.

## Acceptance
- [ ] Phone 375px: planner, mentor and practice show their primary action with the same fill, shape and emphasis; the practice action is either a normal-sized FAB or a full-width bottom bar, never a stretched FAB
- [ ] Desktop 1200px+: same emphasis scale; no pill stretched across the desktop canvas
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
