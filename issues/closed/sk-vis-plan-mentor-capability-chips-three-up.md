# Mentor capability chips can never sit three-up: the row misses the content width by 4dp

Status: claimed by codex-dec13 at 2026-12-13T00:13:47Z
Shard: plan
Screenshots:
- build/screenshots/20261212-205653-e33ccc09/mentor_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-205653-e33ccc09/mentor_empty_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-205653-e33ccc09/mentor_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-205653-e33ccc09/mentor_empty_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261212-205653-e33ccc09/mentor_screen_en_375_light.png (375px phone, welcome state)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (MentorWelcome._buildFeatureChip, ~line 1762)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, ConstrainedBox maxWidth 520 + EdgeInsets.all(32), ~lines 28-31)

## Current
The three capability chips under the mentor welcome are hard-sized to
`148 * textScaler.scale(14) / 14` dp each and laid out in a `Wrap(spacing: 8)`.
At 1.0x that is 3 × 148 + 2 × 8 = 460dp, but `EmptyStateWidget` gives the
footer only 520 − 2 × 32 = 456dp, so the third chip can never share the first
row: every render is 2 + 1, with the lone chip centred on its own line. This
happens even on a 1200px desktop where there is hundreds of dp of spare width
outside the 520dp state column, and it is visible in en and es, light and
dark. At 2.0x each chip grows to 296dp, so the wrap degrades to one chip per
row (three rows) on a 375px phone.

## Proposed
Widget-level change in `mentor_screen.dart` (`MentorWelcome._buildFeatureChip`
/ its caller): stop hard-coding the chip width and derive it from the actual
footer width, e.g. wrap the `Wrap` in a `LayoutBuilder` and set
`chipWidth = ((constraints.maxWidth - 2 * 8) / 3).clamp(minChip, 148 * scale)`,
so the three chips stay equal and sit three-up whenever the column allows it
and wrap gracefully when it does not. Keep the 8dp spacing and the existing
labels/ellipsis behaviour. This is a widget-level fix; no screen or system
changes are needed.

## Acceptance
- [ ] Phone 375px: chips keep equal widths, no label truncation at 1.0x or 2.0x, in en and es
- [ ] Desktop 1200px+: all three chips render on one centred row in en and es, light and dark
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
