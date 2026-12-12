# Chat composer separator is a 0.5dp hairline while every other rule uses the 1dp divider token

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-041229-108be490/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-041229-108be490/mentor_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-041229-108be490/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-041229-108be490/tutor_screen_en_375_light.png (375px phone)
Source:
- lib/core/widgets/conversation_input.dart (composer container `Border(top: BorderSide(color: outlineVariant, width: 0.5))`, ~lines 149-162)
- lib/core/theme/app_theme.dart (dividerTheme thickness 1, ~lines 239-242; high-contrast thickness 2, ~lines 344-347 and ~lines 470-473)

## Current
The separator above the chat composer is hand-built at half the weight of the app's divider. Measured in 2x device pixels on this run: in `mentor_screen_en_375_light.png` the composer rule at y=1479 is exactly 1 device px of #CBC4CF (`outlineVariant`), while the two rules above it in the same image (y=136-137 and y=350-351) are 2 device px of the same colour. The same 1-px-vs-2-px split repeats at 1200 (`y=1451` vs `y=176-177`/`350-351`) and in dark mode (`#49454E` 1 px at y=1479 vs 2 px at y=136-137). In the high-contrast themes the themed divider doubles to 2dp, so the composer edge would be four times lighter than every neighbouring rule. Because `ConversationInput` is shared by tutor and mentor (and any other chat surface), the separator weight silently changes per screen while list dividers stay on the token.

## Proposed
Widget-level fix in `conversation_input.dart`: stop hard-coding the half-pixel border and take the rule from the theme, e.g. `Border(top: BorderSide(color: theme.dividerTheme.color ?? colorScheme.outlineVariant, width: theme.dividerTheme.thickness ?? 1))`, or simply render a `Divider(height: 1)` above the input row. If a deliberately lighter hairline is the design intent, add it as a named token (e.g. `AppSpacing`/theme `hairlineWidth: 0.5`) and use it for every separator that wants it, instead of one widget overriding the divider weight locally. Do not change the composer's fill, padding or pill field.

## Acceptance
- [ ] Phone 375px: the composer separator and every `Divider` in mentor/tutor render at the same device-pixel thickness (2 px at DPR 2) in light and dark
- [ ] Desktop 1200px+: same thickness match
- [ ] High-contrast themes: separator matches the 2dp divider
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
