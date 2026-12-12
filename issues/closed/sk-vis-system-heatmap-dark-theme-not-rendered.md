# Heatmap dark golden is byte-identical to light; score cells ignore dark theme

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z (took over from codex-vis-fixes, stale)
Shard: system
Screenshots:
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_es_375_dark.png (375px phone, es, dark)
Source:
- test/features/dashboard/presentation/widgets/daily_activity_heatmap_golden_test.dart (buildHeatmap MaterialApp without theme/darkTheme, lines 41-59; themeMode: dark passed to renderWidgetToPng, lines 90-97)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_colorForScore lines 29-36, _legendColor lines 257-270)

## Current
`daily_activity_heatmap_en_375_dark.png` is byte-identical to the light golden
(same md5; same for es and for the 1.0x text-scale shot). Root cause: the
fixture builds its own `MaterialApp` without `theme`/`darkTheme`, so the
`themeMode: ThemeMode.dark` passed to `renderWidgetToPng` is overridden and dark
mode is never rendered - the dark goldens give false confidence. Separately,
`_colorForScore`/`_legendColor` hardcode the light-theme GitHub greens
(#9BE9A8/#40C463/#30A14E/#216E39), so even once dark is rendered the four score
levels will not adapt: the darkest green sits on a dark surface with only
~3:1 contrast.

## Proposed
Two-part fix:
1. Test fixture (test/...): pass `theme: AppTheme.lightTheme()` and
   `darkTheme: AppTheme.darkTheme()` to the fixture MaterialApp (or drop the
   inner MaterialApp so the harness theme applies), then regenerate the dark
   goldens.
2. Widget (lib/...): derive the activity scale from the color scheme in dark
   mode (e.g. dark-mode greens, or a lerp from `scheme.primary` toward
   `scheme.surfaceContainerHighest`), keeping the GitHub-style scale in light
   mode, so the highest score stays distinguishable from the dark surface
   (>=3:1 non-text contrast).

## Acceptance
- [ ] Phone 375px: dark golden differs from the light golden and shows a dark scaffold; all four activity levels stay visually distinct from the "no activity" cell in dark mode (>=3:1 contrast)
- [ ] Desktop 1200px+: same scale renders correctly at wide sizes (no heatmap golden at 1200 exists in this run; verify with a widget test)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
