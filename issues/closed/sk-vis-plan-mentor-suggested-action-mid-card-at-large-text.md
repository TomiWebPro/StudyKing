# Suggested-action card keeps its icon and dismiss button mid-card when the message wraps

Status: claimed by codex-study at 2026-12-12T10:38:17Z
Shard: plan
Screenshots:
- build/screenshots/20261212-061623-4fbea8b7/mentor_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261212-061623-4fbea8b7/mentor_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-061623-4fbea8b7/mentor_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text)
- build/screenshots/20261212-061623-4fbea8b7/mentor_screen_en_375x1.5_light.png (375px phone, 1.5x text)
- build/screenshots/20261212-061623-4fbea8b7/mentor_screen_en_375_light.png (375px phone, 1.0x reference)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildSuggestedActionCard, Row with Icon + Expanded(Text) + IconButton, ~lines 1059-1091)

## Current
The suggested-action card is a `Row` with the default `crossAxisAlignment: center`. At 1.0x the card is short (375px: rect x 13-361dp, y 69-174dp) so centering looks fine. When the message wraps at larger text scales the card grows a lot - y 69-282dp at 1.5x and y 69-426dp at 2.0x on 375, y 89-252dp at 1200x2.0 - but the leading lightbulb icon and the dismiss "X" stay at the card's vertical centre: at 375x2.0 the X glyph is at y 241-254dp (centre 248 = exactly the card centre) while the message's first line starts at y ~88dp, i.e. the dismiss control floats ~160dp below the text it dismisses; same at 1200x2.0 (X centre 171dp vs first line 116dp). The icon and the X read as detached from the message at 1.5x/2.0x.

## Proposed
Widget-level change in `_buildSuggestedActionCard`: align the leading icon and the dismiss button with the first text line instead of the card centre - `crossAxisAlignment: CrossAxisAlignment.start` on the Row, plus a small top padding on the `Icon` and the `IconButton` (e.g. `Padding(padding: EdgeInsets.only(top: 8))`) so they line up with the first line of `bodyMedium`. Keep the card's existing padding and colours. Verify at 1.0x that nothing shifts (there the card is single-line so start-alignment is a no-op visually).

## Acceptance
- [ ] Phone 375px at 1.5x/2.0x: the lightbulb icon and the "X" sit within one text line of the message's first line (top-aligned), not at the card's vertical centre; unchanged at 1.0x, in `en` and `es`.
- [ ] Desktop 1200px+ at 2.0x: same top alignment; the X stays at the card's trailing edge.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
