# Tutor chat bubble avatar and action icons stay fixed while text scales to 2.0x

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: flows
Screenshots:
- build/screenshots/20261212-041229-108be490/tutor_screen_en_375_light.png (375px phone, 1.0x reference)
- build/screenshots/20261212-041229-108be490/tutor_screen_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261212-041229-108be490/tutor_screen_es_375x2.0_light.png (375px phone, es, 2.0x)
- build/screenshots/20261212-041229-108be490/tutor_screen_en_1200x2.0_light.png (1200px desktop, 2.0x)
Source:
- lib/features/teaching/presentation/widgets/chat_bubble.dart (ChatBubble `_buildAvatar`, ~lines 164–197; `_buildMessageFeedback`, ~lines 118–157)
- lib/core/widgets/row_leading.dart (RowLeading.avatar, ~lines 10–25)
- lib/core/utils/responsive.dart (ResponsiveUtils.iconSize, ~line 54)
- lib/core/theme/app_icon_size.dart (AppIconSize.small = 16, inline = 20)

## Current
The bubble text honors the text scale, but its chrome does not. In
`tutor_screen_en_375x2.0_light.png` the tutor/student message text roughly
doubles while the leading avatar stays a fixed 32px circle
(`RowLeading.avatar(compact: true)` = radius 16) with a fixed 20px glyph
(`AppIconSize.inline`), and the speak/thumbs buttons keep 16px glyphs
(`AppIconSize.small`). At 2.0x, `bodyMedium` (14sp) has a line height of
~40 logical px, so the avatar is smaller than a single line of text and reads
as a small dot beside the bubble; at 1.0x the same avatar is ~1.6x the line
height and looks balanced. The same proportions appear at 1200x2.0 and in
`es`, and `ChatBubble` is shared with the mentor chat, so the imbalance is
not tutor-only.

The project already has a clamped icon-scaling helper,
`ResponsiveUtils.iconSize` (`textScaler.scale(base).clamp(base, base * 1.5)`),
used by `StatTile`, `SectionHeader` and `DashboardNavCard`; `ChatBubble`
bypasses it and hardcodes the sizes above.

## Proposed
Widget-level fix in `chat_bubble.dart` (with an optional parameter in
`RowLeading.avatar` so other call sites stay unchanged):
- In `_buildAvatar`, size the glyph with
  `ResponsiveUtils.iconSize(context, AppIconSize.inline)` and scale the circle:
  add an optional `double? radius` to `RowLeading.avatar` and pass
  `16 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5)` (32→48px
  diameter at ≥1.5x), keeping 16 as the default.
- In `_buildMessageFeedback`, use
  `ResponsiveUtils.iconSize(context, AppIconSize.small)` for the speak and
  thumbs glyphs (16→24px at ≥1.5x).
- Scale the 8px avatar gap (and the 4px sender-label gap) with the same
  clamped factor so the spacing stays optically consistent.
The clamp (max 1.5x) matches the existing helper and avoids unbounded growth at
2.0x/3.0x.

## Acceptance
- [ ] Phone 375px at 1.0x: avatar diameter 32px, glyphs 20px/16px, pixel-identical to the current golden
- [ ] Phone 375px at 2.0x: avatar diameter ≥ 40px (at least one scaled body line) and feedback glyphs ≥ 24px; no RenderFlex overflow in en/es, light/dark
- [ ] Desktop 1200px+ at 2.0x: same proportional scaling; bubble max width (640) unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
