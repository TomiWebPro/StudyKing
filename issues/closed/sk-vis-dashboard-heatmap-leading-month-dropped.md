# Heatmap month band drops the leading visible month at 1.4x text scale

Status: claimed by codex-study at 2026-12-12T10:38:14Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-093353-5d7f8868/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-093353-5d7f8868/daily_activity_heatmap_es_375x1.5_light.png (375px phone, es, 1.5x text)
- build/screenshots/20261212-093353-5d7f8868/daily_activity_heatmap_en_375_light.png (375px phone, 1x baseline)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (monthBand label loop, ~lines 226-251)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (stripWidth, ~lines 301-304)

## Current
At the 1.4x axis-label clamp (so both the 1.5x and 2.0x goldens render identically) `rowPitch` is 22dp and the 375px viewport shows 15 of 53 weeks, opening at the newest week. `monthBand` discards any label whose anchor falls left of the viewport start:

```dart
if (x < start || x + width > right) continue;
```

The month just left of the viewport (e.g. "Jul" anchored at week 37, x = 814dp, while the viewport starts at 836dp) is dropped even though most of its week columns are visible, so the band begins with the next month ("Aug"). In `daily_activity_heatmap_en_375x2.0_light.png` the first band label starts well right of the band's left edge, leaving a blank run wider than one week pitch; in `daily_activity_heatmap_en_375_light.png` the same fixture draws its leading label flush at the viewport edge. The es 1.5x golden shows the same gap. The band therefore names fewer months than the grid shows at large text scale.

## Proposed
Widget-level, in `monthBand`: pin the leading visible label to the viewport edge instead of skipping it. When a label's anchor is left of `start` but its weeks are visible, clamp `x` to `start` before the collision check:

```dart
var x = math.min(monthLabels[i].offset * rowPitch, gridWidth - width);
if (x < start) x = start;
if (x < start || x + width > right) continue;
```

Keep the right-to-left loop and the `right = x - 2` guard so labels still never overlap and are never cut mid-word. At 1200px the whole grid fits and nothing changes.

## Acceptance
- [ ] Phone 375px at 1x/1.4x (en and es, light and dark): the month band shows a label for every month with visible week columns, there is no blank run wider than one week pitch at the leading edge, and no two labels overlap
- [ ] Desktop 1200px+: month band unchanged (same labels, same positions)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (hand-written fakes, i18n rules, locale-aware formatting)
