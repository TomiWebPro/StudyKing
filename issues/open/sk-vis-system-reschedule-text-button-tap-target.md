# Mentor "Reschedule lesson" button shrinks to a 40dp tap target under compact density

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-034028-10a52e29/mentor_upcoming_en_375_light.png (375px phone)
- build/screenshots/20261213-034028-10a52e29/mentor_upcoming_es_375_light.png (375px phone, es)
- build/screenshots/20261213-034028-10a52e29/mentor_upcoming_en_1200_light.png (1200px desktop)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildRescheduleSection, TextButton.icon ~lines 1189-1200; `visualDensity: VisualDensity.compact` ~line 1198)
- lib/core/theme/app_theme.dart (textButtonTheme minimumSize ~lines 264-273; `_largeTargetMin = 56` ~line 87, `_defaultTargetMin = 48` ~line 88)
- lib/core/utils/responsive.dart (`minTouchTarget = 48`, ~line 203)

## Current
The reschedule action is the only interactive element in the upcoming-lesson
card, and it sets `VisualDensity.compact`. `ButtonStyleButton` computes its
padded hit area as `kMinInteractiveDimension + densityAdjustment`
(flutter/lib/src/material/button_style_button.dart: `minSize = Size(
kMinInteractiveDimension + densityAdjustment.dx, kMinInteractiveDimension +
densityAdjustment.dy)`), so with compact density (-8dp) the tappable height is
48 - 8 = 40dp - below the Material minimum and below the project's own
`ResponsiveUtils.minTouchTarget` (48). With Large Touch Targets enabled the
theme minimum is 56, but compact density still subtracts 8, yielding 48 instead
of 56. The rendered upcoming card measures 99dp tall at both 375 and 1200,
consistent with a 40dp button (a 48dp button would make it ~107dp).

## Proposed
Widget-level: drop `visualDensity: VisualDensity.compact` from this
`TextButton.icon` (keep the 8dp horizontal padding if the compact width
matters), or keep the compact visuals but restore the target with
`tapTargetSize: MaterialTapTargetSize.padded` plus
`minimumSize: const Size(0, ResponsiveUtils.minTouchTarget)`. Do not change the
surrounding card or its text.

## Acceptance
- [ ] Phone 375px: `tester.getSize` of the reschedule button is >= 48dp high in `en` and `es` with default settings
- [ ] With Large Touch Targets enabled the target is >= 56dp (matching `_largeTargetMin`)
- [ ] Desktop 1200px+: same measurements; the `es` label does not clip or overlap the lesson title
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)


## Gate verdict

BLOCKED. Flutter analysis reported `No issues found!` and the Mentor golden
suite reported `+46: All tests passed!`, including all eight reschedule
target checks. The required staging command would include unrelated work,
including changes in the same Mentor screen and golden test files.

```text
$ git add --dry-run lib test | awk 'NR <= 5 {print} END {print NR " paths would be staged"}'
add 'lib/core/constants/app_api_config.dart'
add 'lib/core/constants/security_config.dart'
add 'lib/core/data/database_migration.dart'
add 'lib/core/data/extraction/asr_engine.dart'
add 'lib/core/data/hive_initializer.dart'
188 paths would be staged
```

For the next handoff, isolate the reschedule row and button changes and their
fixture and size assertions in a clean checkout based on master. Keep
`VisualDensity.standard` so compact desktop defaults preserve the theme's
48dp and 56dp minimum heights. Carry the upcoming-row layout change if the
Spanish label needs it. Rerun the same Mentor analysis and golden suite against
that isolated diff. Leave the unrelated repository, localization, retry-banner,
and golden matrix edits in their existing workspace.
