# Next Up tile leading icon and chevron stay fixed while tile text doubles at 2.0x

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_375_light.png (375px phone, 1.0x)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_es_375x2.0_light.png (375px phone, es, 2.0x)
- build/screenshots/20261214-041804-8761c967/dashboard_screen_en_1200x2.0_light.png (1200px desktop, 2.0x)
Source:
- lib/features/dashboard/presentation/widgets/next_up_card.dart (`_buildActionTile` ListTile ~lines 118-134; `RowLeading.icon` ~line 128; `DirectionalChevron` ~line 131; "all caught up" icon ~line 56)
- lib/core/widgets/row_leading.dart (`RowLeading.icon` fixed `AppIconSize.action` ~line 9; `DirectionalChevron` default size ~lines 41-53)

## Current
The weak-topic tile's leading icon is painted by `RowLeading.icon`, which hard-codes `AppIconSize.action`, and the trailing `DirectionalChevron` receives no `size`. Measured from the PNGs, the red psychology glyph is 31x36 device px with exactly 579 ink px at 1.0x, 1.5x and 2.0x - pixel-identical - while the ListTile title (`bodyMedium`) and subtitle (`bodySmall`) double. The "all caught up" empty state has the same problem with its fixed `AppIconSize.inline` check icon (~line 56). The app already clamps other dashboard iconography at 1.5x (nav card 1.51x at 2.0x, `SummaryRow`, `SectionHeader`), so Next Up is inconsistent with the cards directly below it.

## Proposed
Widget-level change in `next_up_card.dart`: use a clamped size for the leading and trailing icons, e.g. `final iconSize = ResponsiveUtils.iconSize(context, AppIconSize.action);`, render the leading glyph as `Icon(icon, size: iconSize, color: iconColor)` (or give `RowLeading.icon` an optional size), and pass `DirectionalChevron(size: iconSize, ...)`. Apply the same clamp to the empty-state check icon. Keep ListTile's vertical centring and `contentPadding` unchanged.

## Acceptance
- [ ] Phone 375px at 2.0x: leading icon and chevron >= 1.4x their 1.0x size and still fit the ListTile leading/trailing slots without overflow in en and es
- [ ] Phone 375px at 1.0x: pixel-identical to the current golden
- [ ] Desktop 1200px+: unchanged at 1.0x, same clamp at 2.0x
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
