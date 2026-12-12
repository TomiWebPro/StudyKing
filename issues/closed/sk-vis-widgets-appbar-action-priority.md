# App-bar action clusters have no shared cap or priority policy across peer screens

Status: claimed by codex-study at 2026-12-12T10:38:18Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-103322-cb831ec2/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-103322-cb831ec2/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-103322-cb831ec2/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-103322-cb831ec2/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-103322-cb831ec2/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261212-103322-cb831ec2/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-103322-cb831ec2/app_shell_settings_en_375_light.png (375px phone)
Source:
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar, `actions` passed straight to AppBar, ~lines 4-42)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (xs collapses 3 actions into one overflow, else 3 IconButtons, ~lines 22-58)
- lib/features/mentor/presentation/mentor_screen.dart (analytics + help + volume + overflow, no breakpoint gate, ~lines 761-803)
- lib/features/teaching/presentation/tutor_screen.dart (slides + volume + overflow, ~lines 882-920)
- lib/features/planner/presentation/planner_screen.dart (`_PlanSwitcher` + overflow, ~lines 292-296)
- lib/features/lessons/presentation/lesson_list_screen.dart (single AI-tutor IconButton, ~lines 172-179)
- lib/features/practice/presentation/screens/practice_screen.dart (explicit `actions: const []`, ~line 1042)

## Current

The same `ScreenAppBar` renders a different trailing cluster on every tab at the same 375dp width (measured from the current goldens, light theme):

- Dashboard: 1 control (the overflow ⋮). At xs the three actions Export / Settings / Quick Guide are deliberately collapsed into it (`dashboard_header.dart` lines 43-54); at ≥sm all three become IconButtons.
- Lessons: 1 control (AI tutor).
- Practice: 0 controls (`actions: const []`).
- Planner: 2 controls (plan switcher + ⋮).
- Tutor: 3 controls (slides + volume + ⋮) once initialized.
- Mentor: up to 4 controls (analytics + help + volume + ⋮) once initialized - no breakpoint gate, so the cluster occupies up to 192dp of a 375dp bar.
- Settings (in the shell): 0 controls.

So the identical secondary action is exposed differently on peer screens: Quick Guide is a menu row on Dashboard at xs (because the whole cluster collapses) but a dedicated `help_outline` IconButton on Mentor at the same width. The title area is squeezed accordingly - Dashboard's title has ~311dp of room, Mentor's ~183dp - and only Mentor/Tutor still fit at 1.0x. `ScreenAppBar` itself has no cap, ordering rule or overflow fallback; each screen re-invents the cluster (94 `actions:` call sites in `lib/features`), some gating on breakpoint and some not.

Related filed issues (not duplicates): `sk-vis-widgets-appbar-title-text-scale` covers the title at large text, `sk-vis-dashboard-header-actions-unguttered` covers the action gutter at tablet widths, `sk-vis-widgets-overflow-menu-item-anatomy` covers the menu rows.

## Proposed

Widget-level: move the breakpoint policy into `ScreenAppBar` instead of each screen. Give it an action-descriptor API - `List<AppBarAction>` where `AppBarAction` carries `icon`, `label`, `onSelected`, and an optional `primary` flag - and render it as:

- xs/sm (<840dp): at most 2 `primary` actions as IconButtons, everything else inside one standard `PopupMenuButton` (the same `MenuActionLabel` rows on every screen);
- md/lg: all actions as IconButtons, same order as the menu;
- never accept a pre-built `PopupMenuButton` from a screen (Dashboard is the only screen doing it right today).

Migrate Dashboard, Mentor, Tutor, Planner and Lessons to the descriptor API; Practice and Settings stay with an empty list. Keep every existing icon, label and callback - this is a placement/priority change, not a feature change.

## Acceptance

- [ ] Phone 375px: Dashboard, Lessons, Practice, Tutor, Planner and Mentor show at most 2 trailing IconButtons plus the same overflow trigger, and the overflow trigger sits at the same gutter on all of them (after `sk-vis-dashboard-header-actions-unguttered` is fixed, at the title gutter)
- [ ] Quick Guide / Help is reachable from the same place (the overflow at xs) on Dashboard and Mentor
- [ ] Desktop 1200px+: all actions are visible as IconButtons, in the same order as the xs menu, with no title truncation
- [ ] No feature screen constructs its own `PopupMenuButton` for app-bar actions
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
