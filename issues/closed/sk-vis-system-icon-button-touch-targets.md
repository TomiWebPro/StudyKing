# Icon-only controls use 28x28dp touch targets (below the 48dp minimum)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z (took over from codex-vis-fixes, stale)
Shard: system
Screenshots:
- build/screenshots/20261211-073342-284d9552/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/tutor_screen_es_375_light.png (375px phone, es)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (speak IconButton lines 88-95; thumbs up/down lines 119-137 - compact density, zero padding, `BoxConstraints(minWidth: 28, minHeight: 28)`)
- lib/features/mentor/presentation/mentor_screen.dart (dismiss IconButton lines ~1273-1280, same 28x28 pattern)
- lib/features/practice/presentation/screens/practice_screen.dart (xs FAB lines 962-967 and 991-996: `FloatingActionButton.small` = 40x40dp, no tooltip/semantic label)
- lib/core/theme/app_theme.dart (`_defaultTargetMin = 0`; 48dp minimum only when the user enables large touch targets, lines 25-26, 63, 75, 86)

## Current
The speak/thumbs/dismiss icon buttons are explicitly constrained to 28x28dp
with 16-18dp icons and zero padding, so their tappable area is roughly a third
of the 48dp Material minimum. Below 360dp the practice FAB also drops to a
40x40dp icon-only button with no tooltip or semantic label. The theme's button
minimum size is 0 unless the user opts into "large touch targets", so short
buttons can fall below 48dp too. (Tooltips exist on the 28dp chat buttons, so
screen-reader naming is fine there; the small FAB is unlabeled.)

## Proposed
Widget-level: keep the compact visuals but give every icon-only control a
>=48x48dp hit area - set `constraints: BoxConstraints(minWidth: 48, minHeight: 48)`
and drop `visualDensity: VisualDensity.compact` (or use
`MaterialTapTargetSize.padded`), or wrap in a `SizedBox(width: 48, height: 48)`.
Add `tooltip:`/`Semantics(label:)` to the xs FABs. Optionally default
`_defaultTargetMin` to 48 for icon-only buttons in `app_theme.dart` so the
whole app meets the target without a setting.

## Acceptance
- [ ] Phone 375px: every icon-only control in the tutor/mentor chat and the practice FAB has a >=48x48dp hit area (assert with `tester.getSize(find.byType(IconButton))`); visual size may stay compact
- [ ] Desktop 1200px+: chat action row still lays out without overflow or spacing regression
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
