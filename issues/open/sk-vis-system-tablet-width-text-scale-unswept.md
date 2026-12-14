# 768px tablet layout is never rendered above 1x text: 24 PNGs in the run, zero 1.5x/2.0x cells

Status: open
Shard: system
Screenshots:
- build/screenshots/20261214-024728-38ea246c/dashboard_screen_en_768_light.png (768px tablet, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/practice_screen_en_768_light.png (768px tablet, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/planner_screen_es_768_dark.png (768px tablet, es, dark, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/mentor_screen_es_768_dark.png (768px tablet, es, dark, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/dashboard_screen_en_1200x2.0_light.png (1200px desktop, 2.0x - swept, for comparison)
- build/screenshots/20261214-024728-38ea246c/app_shell_en_800x2.0_light.png (800px landscape, 2.0x - the only 2x cell at a tablet-class width, and only for the shell)
Source:
- test/helpers/visual_goldens.dart (default `sweep = [phone, desktop]` ~line 51; sweep loop ~lines 102-115; accessibility block runs only at `[phone, desktop]` ~lines 62-86)
- lib/core/utils/responsive.dart (breakpoints `xsMax = 600`, `smMax = 840`, `mdMax = 1200` ~lines 24-26; `isTablet` ~lines 18-19)
- lib/main.dart (`isWideScreen = ...isTablet` switches bottom NavigationBar to NavigationRail ~lines 856-905)

## Current
Text scale is swept only at 375 and 1200 width (plus 800 for the shell and dashboard), so the 768px tablet width is rendered exclusively at 1.0x: all 24 PNGs in the run at that width (6 screens x en/es x light/dark) are exactly 1536x2048 device px, and no `*_768x1.5_*` or `*_768x2.0_*` file exists. 768 is `ScreenBreakpoint.md` - the tablet branch that lays out differently from both phone and desktop (rail instead of bottom bar at 840+, wider grids) - and it is also excluded from the accessibility guideline block, which only runs at phone and desktop. The same screens do have 1.5x/2.0x cells at 375 and 1200, so the one width between them is the only one where large-text behavior is completely unknown.

## Proposed
Test-matrix change only:
- Add `Size(768, 1024)` to `sweep` for the six screen matrices and `app_shell` (2.0x only, to bound growth), so en/es x light gain scaled cells.
- If a 768x2.0 cell overflows or clips, fix the tablet layout rather than removing the cell.

## Acceptance
- [ ] Phone 375px: existing 1x/1.5x/2.0x cells are unchanged
- [ ] Tablet 768px: every screen exports a 2.0x cell in en and es with no RenderFlex overflow and no clipped text
- [ ] Desktop 1200px+: existing cells are unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
