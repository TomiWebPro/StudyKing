# Phone bottom-nav labels ignore the user's text scale while the desktop rail honors it

Status: claimed by codex-study at 2026-12-12T10:39:34Z
Shard: system
Screenshots:
- build/screenshots/20261212-060336-954c8f30/app_shell_en_375x2.0_light.png (375px phone, text scale 2.0)
- build/screenshots/20261212-060336-954c8f30/app_shell_es_375x2.0_light.png (375px phone, es, text scale 2.0)
- build/screenshots/20261212-060336-954c8f30/app_shell_en_1200x2.0_light.png (1200px desktop, text scale 2.0 - NavigationRail comparison)
- build/screenshots/20261212-060336-954c8f30/app_shell_en_375_light.png (375px phone, 1.0x reference)
Source:
- lib/main.dart (StudyKingShell.build, `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.05, child: NavigationBar(...))`, ~lines 922-939)
- lib/main.dart (StudyKingShell.build, NavigationRail `labelType` switch on text scale, ~lines 895-913)

## Current
On the 375px phone golden at text scale 2.0 ("Home", "Subjects", "Practice", "Mentor", "Focus" in en, "Inicio", "Materias", "Práctica", "Mentor", "Estudio" in es) the bottom-nav labels render at essentially their 1.0x size: the shell wraps the whole `NavigationBar` in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.05, ...)` (main.dart:924-925). Measured on the same PNG the body text doubles while the nav label band height stays ~1x. At 1200px the same shell uses a `NavigationRail` with no such clamp: in app_shell_en_1200x2.0_light.png the rail's label text band is 36 device px tall versus 18 at 1.0x (exactly 2x), the rail widens from 80dp to ~136dp to fit, and `labelType` switches to `selected` because `MediaQuery.textScalerOf(context).scale(14) > 21` (main.dart:900-902). So identical navigation chrome follows completely different accessibility rules depending on viewport width, and phone users who explicitly scale text (or raise the Font Size setting, which the rest of the app honors up to 2.0x) get labels at roughly half the requested size.

## Proposed
System-level change in `lib/main.dart` (shell chrome, not widget polish):
- Remove the 1.05 clamp and let the bar inherit the app's text scaler. Material's `NavigationBar` already clamps its own labels to a safe factor, and at very large scales the bar can switch `labelBehavior` to `NavigationDestinationLabelBehavior.onlyShowSelected` (mirroring the rail's `NavigationRailLabelType.selected` rule) so the 80dp bar never clips.
- If a clamp must stay for layout safety, raise it to the Material default (1.3x) instead of 1.05x and apply the same policy to the rail, so both layouts agree.
- Keep en and es labels fully readable (no ellipsis/clipping) at 375px.

## Acceptance
- [ ] Phone 375px at text scale 2.0: bottom-nav labels are visibly scaled (or the bar intentionally switches to selected-only labels) instead of staying at ~1.05x; no label is clipped in en or es.
- [ ] Desktop 1200px+: NavigationRail keeps its current full-label behavior at 2.0x, so bar and rail follow one documented rule.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
