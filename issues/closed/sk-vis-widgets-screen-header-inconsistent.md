# Tab-root headers use three different structures

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone, Subjects tab)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (DashboardHeader: title Row ~lines 14-29, actions Row ~lines 31-57, XS Column branch ~line 63)
- lib/features/practice/presentation/screens/practice_screen.dart (AppBar ~line 1036)
- lib/features/lessons/presentation/lesson_list_screen.dart (AppBar ~line 159)
- lib/features/mentor/presentation/mentor_screen.dart (AppBar title Row ~lines 754-764)
- lib/features/planner/presentation/planner_screen.dart (AppBar ~line 281)
- lib/features/teaching/presentation/tutor_screen.dart (AppBar ~line 897)

## Current
The four tab roots do not share a header. Dashboard uses a custom `DashboardHeader`: a leading `Icons.dashboard`, a **bold** `headlineMedium` title, and three icon actions that at 375px (`isXs`) drop to a second row below the title, roughly doubling the header height. Subjects and Practice use a stock `AppBar` with a regular-weight title, actions inline and no leading icon. Mentor uses a stock `AppBar` whose title is a `Row` of a sparkle icon + 8dp gap + `Flexible(Text)`, so its title starts one icon-width further right than every other tab root and it is the only one with an icon in the title. Both `headlineMedium` and `titleLarge` resolve to the same font size in `AppTheme.createTextTheme`, so the visible delta is the bold weight plus this structural icon/action placement - but the jump in title position, header height and action row when switching tabs is real. At 1200px the dashboard keeps its custom header, so this is not just a narrow-width fallback.

## Proposed
One shared `AppHeader` widget (e.g. `lib/core/widgets/app_header.dart`) for tab roots: one documented title style, one leading-icon policy (either every tab root shows its destination icon or none do), and actions that collapse to a single overflow menu below `md` instead of stacking a second row. Migrate `DashboardHeader` to it (keep `headingLevel: 1` semantics), and remove Mentor's title icon (or add it consistently everywhere). Pushed detail screens keep a Material `AppBar` with a back button. Coordinate with `sk-vis-system-dashboard-header-truncates-at-phone-width`: that issue covers the ellipsized dashboard title at 375px, this one covers the shared component and cross-tab consistency.

## Acceptance
- [ ] Phone 375px: Dashboard, Subjects, Practice and Mentor render the same header height, title style and title x-position; actions use one placement pattern on all four
- [ ] Desktop 1200px+: the same header component is used at all widths; switching tabs does not change title size/weight or action placement
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
