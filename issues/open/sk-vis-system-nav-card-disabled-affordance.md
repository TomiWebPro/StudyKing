# Nav card paints a chevron and announces "button" even with onTap: null; enabled state never goldened

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/dashboard_nav_card_en_375_light.png (375px phone)
- build/screenshots/20261213-044513-5f8eb91d/dashboard_nav_card_en_375_light_rtl.png (375px phone, RTL)
- build/screenshots/20261213-044513-5f8eb91d/dashboard_nav_card_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-044513-5f8eb91d/dashboard_nav_card_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (Semantics wrapper ~lines 32-36; unconditional chevron ~lines 65-71)
- lib/core/widgets/row_leading.dart (DirectionalChevron ~lines 41-54)
- test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart (onTap: null fixture ~line 38; RTL cells ~lines 51-71)

## Current
Every nav-card golden builds the card with `onTap: null`, so all eight matrix
cells plus both RTL cells show the non-interactive state. The widget still
renders the trailing `DirectionalChevron` (the standard "opens a page"
affordance) and wraps itself in `Semantics(button: true, ...)` with a null
`onTap`, so assistive tech announces a button that has no action, and sighted
users see a card that promises navigation but does nothing. Conversely, the
normal interactive state (`onTap != null`, InkWell splash/hover/focus) has no
golden at all, so a regression there would not appear in any PNG - and the
goldens are the only visual record for this widget.

## Proposed
Widget-level change in `dashboard_nav_card.dart`:
- Only include the trailing `DirectionalChevron` when `onTap != null` (or paint
  it with `onSurface.withValues(alpha: .38)` in the disabled case), and pass
  `button: onTap != null` (with `enabled: false` when disabled) to `Semantics`.
- Extend `dashboard_nav_card_golden_test.dart` with an enabled cell
  (`onTap: () {}`) at 375 and 1200, en and es, light and dark, plus one RTL
  enabled cell, so the interactive affordance is covered instead of only the
  stand-in.

## Acceptance
- [ ] Phone 375px: with `onTap: null` no chevron is painted and the card is not announced as an actionable button; with a non-null `onTap` a golden exists in en and es, light and dark
- [ ] Desktop 1200px+: same checks at 1200 px, including one RTL enabled cell
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
