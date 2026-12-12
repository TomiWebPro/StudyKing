# Nav card RTL chevron is double-mirrored and points back into the card

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-103054-6b7f1b60/dashboard_nav_card_en_375_light.png (375px phone, LTR)
- build/screenshots/20261211-103054-6b7f1b60/dashboard_nav_card_en_375_light_rtl.png (375px phone, RTL)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard trailing `Icon`, ~lines 47-52)

## Current
In the RTL golden the chevron is correctly moved to the leading (left) edge, but the glyph points **right**, back into the card content, instead of left (the forward direction in RTL). The rendered glyph is pixel-identical to the LTR `chevron_right`. Cause: the code manually picks `Icons.chevron_left` when `Directionality` is RTL, but `Icons.chevron_left` has `matchTextDirection: true`, so the framework mirrors it again under RTL and it renders as a right-pointing chevron. The manual mirror and the automatic mirror cancel out.

## Proposed
Drop the manual direction branch and always use `Icons.chevron_right`:
```dart
Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
```
The framework's `matchTextDirection` then renders it as a left-pointing chevron in RTL (and keeps it right-pointing in LTR). Widget-level change in `dashboard_nav_card.dart`; regenerate `dashboard_nav_card_en_375_light_rtl.png` since the current golden records the bug.

## Acceptance
- [ ] Phone 375px LTR: chevron stays at the right edge, pointing right (unchanged)
- [ ] Phone 375px RTL: chevron at the left edge points left, away from the text
- [ ] Desktop 1200px+: same behavior at wide widths
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
