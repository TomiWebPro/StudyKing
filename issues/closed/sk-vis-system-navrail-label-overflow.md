# NavigationRail labels overflow the rail at text scale 1.5x / 2.0x

Status: claimed by codex-study at 2026-12-12T10:39:34Z
Shard: system
Screenshots:
- build/screenshots/20261212-090956-93049a1c/app_shell_en_1200x1.5_light.png (1200px desktop, text scale 1.5)
- build/screenshots/20261212-090956-93049a1c/app_shell_en_1200x2.0_light.png (1200px desktop, text scale 2.0)
- build/screenshots/20261212-090956-93049a1c/app_shell_es_1200x2.0_light.png (1200px desktop, text scale 2.0, es)
Source:
- lib/main.dart (StudyKingShell, NavigationRail ~895-913; label Text ~910)
- lib/main.dart (bottom NavigationBar clamp ~924-925, existing precedent)

## Current
At 1200px the shell uses a fixed-width (80dp) NavigationRail. With text scale 1.5 or 2.0 the English destination labels are painted at nearly full size but the rail does not grow and the labels are not ellipsized: in app_shell_en_1200x2.0_light.png the ink of "Dashboard" spans ~117dp against an ~80dp rail interior and spills across the VerticalDivider into the page body (at 1.5x it is ~89dp, still past the divider). Spanish ("Panel") happens to fit because it is short. The bottom NavigationBar in the same widget is already wrapped in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.05)` (lines 924-925), so the rail is the only unclamped navigation surface.

## Proposed
System/navigation-level fix in `StudyKingShell`:
- Wrap the `NavigationRail` in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3)` mirroring the bottom bar, or
- keep the user scale but constrain the label: `label: SizedBox(width: <rail interior>, child: FittedBox(fit: BoxFit.scaleDown, child: Text(d.label, maxLines: 1)))`, and optionally let `NavigationRail.minWidth` grow with `MediaQuery.textScalerOf(context)`.
Prefer the clamp for consistency with the existing bottom-bar behaviour; add a widget test that pumps the shell at textScaleFactor 2.0 on a 1200px surface.

## Acceptance
- [ ] Phone 375px: bottom NavigationBar behaviour unchanged (existing 1.05 clamp), labels still fully readable.
- [ ] Desktop 1200px+: at text scale 1.5 and 2.0, en and es, light and dark, no NavigationRail label ink crosses the rail's right edge/divider and no label overlaps body content; every destination label stays legible.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
