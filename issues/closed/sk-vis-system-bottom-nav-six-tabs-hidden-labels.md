# Bottom nav squeezes six tabs and hides every unselected label

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop, NavigationRail comparison)

Source:
- lib/main.dart (StudyKingShell.build, NavigationBar, ~line 842-859)
- lib/main.dart (_buildDestinations, ~line 357-395)
- lib/core/theme/app_theme.dart (navigationBarTheme, ~line 141-147)

## Current
The 375px phone goldens show a bottom NavigationBar with six destinations (Dashboard, Subjects, Practice, Mentor, Focus Mode, Settings) packed into 375dp, i.e. ~62dp per destination. Because the widget sets `labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected` (main.dart:851), only the selected "Home"/"Inicio" destination renders a label; the other five are icon-only, so Mentor, Focus and Settings are distinguishable only by their icons. The app theme itself specifies `alwaysShow` (app_theme.dart:144), and at 1200px the NavigationRail renders all six labels ("Home, Lessons, Practice, Mentor, Focus, Settings" / "Inicio, Lecciones, Práctica, Mentor, Enfoque, Ajustes"), so the same navigation has different label rules depending on width. Material 3's NavigationBar is specified for 3-5 destinations; six is what forces the label suppression.

## Proposed
System-level navigation change (shell-level, not widget polish):
- Phone (xs/sm): keep at most five destinations in the NavigationBar and move Settings to a header action / overflow on the dashboard, or replace the six-tab bar with a NavigationDrawer (hamburger) if all six must stay.
- If six stay in a bar, set `labelBehavior: alwaysShow` and verify en and es labels fit (short es labels: "Inicio", "Clases", "Práctica", "Mentor", "Enfoque", "Ajustes").
- Tablet/desktop (md/lg): keep the NavigationRail, but make its destination set match the phone bar so nothing is reachable in only one layout.
- Use `SafeArea`/`MediaQuery.padding` for the bar so it stays above gesture insets.

## Acceptance
- [ ] Phone 375px: at most 5 destinations in the bottom bar, and every visible destination shows a readable label in en and es (no ellipsis, no clipped label).
- [ ] Desktop 1200px+: the NavigationRail exposes the same destination set as the phone bar (Settings reachable from both), with full labels.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
