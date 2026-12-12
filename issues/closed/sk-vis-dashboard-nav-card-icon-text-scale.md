# Nav card leading icon stays 32px while its text doubles at 1.5x/2.0x text scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone, textScale 1.0)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375x1.5_light.png (375px phone, textScale 1.5)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375x2.0_light.png (375px phone, textScale 2.0)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard Row ~lines 33-53, `Icon(icon, ..., size: 32)` ~line 35)

## Current
The leading icon is hard-coded at `size: 32` while the title (`titleMedium`) and
subtitle (`bodySmall`) scale with the system text size. At 1.0x the icon is
slightly taller than the two text lines together and anchors the row; at 2.0x the
title alone is already ~32px tall per line and the subtitle doubles too, so the
icon reads as a small badge floating next to oversized text (the 2.0x golden
shows a 32px book glyph against ~64px of stacked text). The trailing chevron has
the same problem (`Icon(...)` without a size, which does not scale either). The
row's vertical centring then leaves the icon visually misaligned with the first
line of the title.

## Proposed
Widget-level (dashboard_nav_card.dart): scale the leading icon with a clamp, e.g.
`size: MediaQuery.textScalerOf(context).scale(32).clamp(32.0, 48.0)`, and align
the Row's children to the title's first line (`crossAxisAlignment:
CrossAxisAlignment.start` with a small top padding on the icon) so the icon stays
anchored to the title at any scale. Leave the chevron at its default size but
apply the same clamp if it should grow. Keep the 1.0x layout pixel-identical.

## Acceptance
- [ ] Phone 375px at 1.0x: nav card pixel-identical to the current golden
- [ ] Phone 375px at 1.5x/2.0x: leading icon is at least as tall as one line of the title and no taller than 48px, vertically anchored to the title (not the whole column), no overflow in en/es or RTL
- [ ] Desktop 1200px+: unchanged layout, no overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
