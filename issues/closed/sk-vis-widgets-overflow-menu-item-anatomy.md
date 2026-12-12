# App-bar overflow menus mix plain text rows, icon ListTiles and a dense variant

Status: claimed by codex-study at 2026-12-12T10:38:20Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-053703-9ecbef64/dashboard_screen_en_375_light.png (375px phone, overflow trigger)
- build/screenshots/20261212-053703-9ecbef64/mentor_screen_en_375_light.png (375px phone, overflow trigger)
- build/screenshots/20261212-053703-9ecbef64/tutor_screen_en_375_light.png (375px phone, overflow trigger)
- build/screenshots/20261212-053703-9ecbef64/planner_screen_en_375_light.png (375px phone, overflow trigger)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (PopupMenuItem with plain Text, ~line 43; actions as icon buttons at >=sm, ~lines 37-48)
- lib/features/mentor/presentation/mentor_screen.dart (PopupMenuItem > ListTile with leading icon, default density, ~lines 796-804)
- lib/features/teaching/presentation/tutor_screen.dart (PopupMenuItem > ListTile with leading icon, default density, ~lines 947-962)
- lib/features/planner/presentation/planner_screen.dart (PopupMenuItem > dense ListTile, zero content padding, ~lines 317-353)

## Current

The same primitive — the overflow `PopupMenuButton` in a tab-root app bar, visible as the kebab icon in each cited still (the menus themselves are closed in the goldens, so the row anatomy is confirmed in source) — is built three different ways:

- Dashboard: `PopupMenuItem(child: Text(label))` — no leading icon, even though the same three actions are rendered as icon buttons on wider layouts.
- Mentor and Tutor: `PopupMenuItem` containing an icon + label `ListTile` at default density.
- Planner: `PopupMenuItem` containing a dense `ListTile` with `contentPadding: EdgeInsets.zero`.

Row height, leading indent and icon presence therefore change depending on which tab you are on, for menus that sit in identical app-bar positions. The same divergence repeats in other popup menus across the app (content library and question bank use plain `Text` rows; subject topics use icon `ListTile`s), so there is no single menu-item language.

## Proposed

Widget-level: add one shared menu item builder under `lib/core/widgets/` (e.g. `app_popup_menu_item.dart`) with a fixed contract: leading icon from the shared icon scale, `titleMedium`/`bodyMedium` label, fixed 48dp row height, one density and one horizontal padding. Migrate the four tab-root app bars first (dashboard, mentor, tutor, planner) and keep the Dashboard phone menu's icons aligned with its desktop icon buttons. Other popup menus can follow in separate sweeps.

## Acceptance

- [ ] Phone 375px: overflow menus on Dashboard, Mentor, Tutor and Planner open with identical row height, leading indent, icon size and label style; Dashboard rows show the same icons as the >=sm icon buttons
- [ ] Desktop 1200px+: icon-button app bars are unchanged and any remaining popup menus use the same item anatomy
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
