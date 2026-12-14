# Heatmap's zero-activity state is a bare grey year with no explanation - and it is never goldened

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_375_light.png (375px phone; populated fixture - the only state rendered)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (columns loop synthesizes a zero entry for every in-range day, ~lines 106-127; default selection `days.last`, ~lines 140-146; readout gated on `_selectedDate != null`, ~lines 402-409; legend, ~lines 450-475)
- lib/features/dashboard/presentation/dashboard_screen.dart (heatmap card in the non-first-run branch, ~lines 292-301; `statsAppearAfterLearning` used only in the `isFirstRun` branch, ~lines 200-212)
- lib/l10n/app_en.arb (`heatmapDays` ~line 96, `heatmapNoActivity` ~line 3053, `statsAppearAfterLearning` ~line 8168)
- test/features/dashboard/presentation/widgets/daily_activity_heatmap_test.dart (empty-trend tests assert only the header and 'Less', ~lines 174-188)

## Current
All 32 heatmap PNGs in this run come from a 7-day fixture, so the widget's zero-activity state is never pictured. In source, when `dailyTrend` is empty the widget still synthesizes one zero entry for every day of the trailing year, selects `days.last` (today), announces `Activity on 0 days` as the Semantics container label with value `<today>: No activity`, paints 53 weeks of level-0 cells plus the Less/More legend, and hides the day readout because `_selectedDate` is null. The same wall renders when every entry has `attempts == 0`. This is not an edge case: the dashboard only hides the stats cards while `isFirstRun` is true (checklist incomplete AND no data), so as soon as the checklist is complete - or any unrelated data source becomes non-empty - the heatmap card is shown even with an empty trend. A first-time user gets a year of grey squares, an unexplained colour ramp, and no hint about what the card will show once they study.

## Proposed
Widget-level change in `daily_activity_heatmap.dart` (keep the populated layout untouched):
- Option A (preferred): when `days.every((d) => d.attempts == 0)`, keep the `SectionHeader` and replace the month band + weeks grid + legend with a compact empty block: calendar icon, one line from a new ARB key `heatmapEmpty` ("Your study days will appear here" / "Tus días de estudio aparecerán aquí"), optionally a text button that starts practice. Make the Semantics container announce the same sentence instead of `0 days` + a hidden value.
- Option B: keep the grid but drop the legend and overlay a centered caption chip on it.
Do not reuse `heatmapDays` (it is a data summary, not an explanation) and do not change the populated cells.

## Acceptance
- [ ] Phone 375px: `dailyTrend: []` and an all-zero trend both render the empty caption in en and es instead of a bare grey year; no overflow at 2.0x text scale
- [ ] Desktop 1200px+: same caption, start-aligned within the strip (per the chosen option, grid/legend removed or overlaid)
- [ ] Semantics: the container announces the empty sentence once - no "0 days" label and no hidden day value
- [ ] Golden cells for the empty state exist for en/es at 375/1200 light (dark optional); the populated cells stay byte-identical
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
