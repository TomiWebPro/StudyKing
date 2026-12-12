# Dashboard header title truncates at phone width (en and es)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z (took over from codex-vis-fixes, stale)
Shard: system
Screenshots:
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_1200_light.png (1200px desktop, reference)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (DashboardHeader.build, Row lines 13-57; title Expanded + ellipsis lines 17-28)
- lib/features/dashboard/presentation/dashboard_screen.dart (DashboardHeader mounted at line 178)

## Current
At 375dp the header Row keeps a leading dashboard icon, three 48dp IconButtons
(export, backup, help) and leaves only ~159dp for the title. Both "Study
Dashboard" and the longer "Panel de Estudios" fill that slot and are ellipsized
to "Study Dash…" / "Panel de Es…"; at 1200dp the full title fits. Pixel check
(2x DPR): title glyphs run x≈91-409 (en) and x≈92-417 (es), i.e. both stop at
the same slot boundary although the es string is longer - proving truncation,
not wrapping.

## Proposed
Widget/screen-level: stop the title from competing with three trailing actions
at phone width. Preferred: collapse export/backup/help into a single overflow
menu (PopupMenuButton) below the `md` breakpoint and keep the three IconButtons
on tablet/desktop. Alternative: move the three actions to a second row or an
end drawer on phones, and/or drop the leading dashboard icon at `isMobile`.
Keep the heading semantics (`headingLevel: 1`) and make sure the es title is
fully readable at 375dp.

## Acceptance
- [ ] Phone 375px: "Study Dashboard" and "Panel de Estudios" both render in full (no ellipsis), light and dark
- [ ] Desktop 1200px+: header unchanged - three icon actions visible and title full
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
