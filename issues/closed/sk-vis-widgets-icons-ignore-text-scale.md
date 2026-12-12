# Shared-widget icons stay fixed while text scales to 2.0x

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone, 1.0x)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375x1.5_light.png (375px phone, 1.5x)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375x1.0_light.png (375px phone, 1.0x)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375x2.0_light.png (375px phone, 2.0x)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (leading `Icon(..., size: 32)` ~line 35; chevron `Icon(...)` with no size ~lines 47-52)
- lib/core/widgets/stat_tile.dart (`Icon(icon, size: 20, ...)` ~line 32)
- lib/core/widgets/section_header.dart (`Icon(icon, size: 20, ...)` ~line 21)

## Current
Measured on the 2x-DPR nav-card sweep: the leading icon's ink stays exactly 57 device px wide (x 44-100) at 1.0x, 1.5x and 2.0x, and the chevron stays 15 px wide (x 679-693) at all three scales - while the title ink grows 29 → 48 → 63 px and the subtitle 23 → 36 → 48 px. In logical terms the 32dp leading icon is ~1.5x the 21.6dp `titleMedium` line box at 1.0x, but only ~0.75x the 43.2dp line box at 2.0x, so the icon/label hierarchy inverts as text grows. The other two shared widgets hard-code the same kind of fixed size: `StatTile` and `SectionHeader` both use a 20dp icon, so in `summary_row_en_375x2.0_light.png` the "Summary" heading is ~40sp next to a 20dp icon and the KPI values dwarf their tile icons. Text honors the scale; icons do not (Flutter's `Icon` does not apply `textScaler`).

## Proposed
Add one shared helper (e.g. `lib/core/utils/icon_scale.dart` → `double scaledIconSize(BuildContext context, double base)` returning `MediaQuery.textScalerOf(context).scale(base).clamp(base, base * 1.5)`) and use it for `SectionHeader` (20), `StatTile` (20), `DashboardNavCard`'s leading icon (32) and chevron (24). Clamping at 1.5x keeps a 2.0x text setting from producing 40-64dp icons. Keep the icons decorative (no new semantics) and regenerate the 1.5x/2.0x goldens.

## Acceptance
- [ ] Phone 375px at 1.0x: icon sizes unchanged (nav leading 32dp, chevron 24dp, stat/section 20dp)
- [ ] Phone 375px at 2.0x: each shared-widget icon grows to its capped size (nav leading 48dp, chevron 36dp, stat/section 30dp); no new text overflow
- [ ] Desktop 1200px+: unchanged at 1.0x
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
