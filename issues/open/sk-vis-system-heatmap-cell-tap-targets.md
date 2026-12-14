# Heatmap day cells are 20-24dp touch targets, below the app's own 48dp minimum

Status: claimed by codex-sk-vis-build at 2026-12-14T08:47:16Z
Shard: system
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (cellSize/rowPitch/weekPitch ~lines 180-195; per-day GestureDetector ~lines 290-311; grid Semantics actions ~lines 333-352)
- lib/core/theme/app_theme.dart (_defaultTargetMin = 48 / _largeTargetMin = 56 ~lines 87-88; button minimumSize ~lines 268-271)
- test/features/dashboard/presentation/widgets/daily_activity_heatmap_test.dart (~lines 88-94 and 155 assert width >= 24/20 and height >= 24)

## Current
Each day is an interactive `GestureDetector` (tap to select, plus tooltip) inside a `SizedBox(width: weekPitch, height: rowPitch)`. `rowPitch = max(24, cellSize + 2)` and `weekPitch = fit >= 20 ? min(fit, rowPitch) : rowPitch`, so the hit box is 24x24 dp on the 375px phone golden and about 22x24 dp on the 1200px desktop golden; on a ~1030px-wide card `fit` is 20, so the horizontal target is only 20dp. 2.0x text does not help: `rowPitch` is already floored at 24, so the x2.0 golden (measured cell band 40 device px = 20dp, pitch unchanged) still has a 24dp target. The widget never consults a large-target setting, while the app theme gives every button at least 48dp (56dp in the large-target mode). The phone golden only shows ~14 of 53 weeks at once, so these tiny squares are the only direct way to pick a day. The existing widget test locks the current sizes in (`>= 24` phone, `>= 20` desktop).

## Proposed
Widget-level change in `daily_activity_heatmap.dart` (keep the GitHub-style year overview):
- Option A (preferred): make the grid a display-only overview (tooltip stays) and add a 48dp control row under the legend: a previous/next `IconButton` pair (>=48x48, 56 in large-target mode) plus the selected date, reusing the existing `page()`/`onIncrease`/`onDecrease` logic.
- Option B: keep per-cell tapping but raise `weekPitch`/`rowPitch` to at least 48x48 dp (56 in large-target mode), accepting ~7 visible weeks on phone and ~25 on desktop with the existing horizontal scrollbar.
Update the test expectations from `>= 20/24` to the guideline minimum and add the heatmap to the guideline-checked golden set.

## Acceptance
- [ ] Phone 375px: every interactive day control is at least 48x48 dp (56x56 in large-target mode), verified by `androidTapTargetGuideline` on the heatmap golden; no overflow in en or es at 2.0x
- [ ] Desktop 1200px+: same minimum at 1x and 2.0x, with the trailing year still reachable by horizontal scroll and the month band still matching the visible weeks
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
