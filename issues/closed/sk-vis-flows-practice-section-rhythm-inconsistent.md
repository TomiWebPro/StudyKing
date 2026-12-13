# Practice screen: Practice Modes header gets half the section gap of its peers

Status: claimed by codex at 2026-12-12T19:20:24Z
Shard: flows
Screenshots:
- build/screenshots/20261212-152230-40c12c96/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-152230-40c12c96/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildBody, `SizedBox(height: ResponsiveUtils.verticalSpacing(context))` at ~line 1388 vs `* 2` at ~lines 1405 and 1407)
- lib/core/utils/responsive.dart (ResponsiveUtils.verticalSpacing, ~line 166: 8dp xs, 20dp lg)

## Current
Only one `verticalSpacing` separates the activity block from the Practice Modes grid, while the two sections below it ("Additional Modes", "Your Subjects") get twice that. At 1200 (20dp spacing) the measured gap from the last recent-session ink to the "Practice Modes" heading is 28.5dp, versus 44.5dp before the "Additional Modes" heading - a 16dp difference that matches the extra `verticalSpacing` plus element padding. The Practice Modes header visually hugs the activity block while peer section headers breathe, so the three sections do not read as siblings.

## Proposed
Use `ResponsiveUtils.verticalSpacing(context) * 2` before `PracticeModeGrid` (or introduce one `sectionGap` constant and use it before every top-level section in `_buildBody`). Screen-level change in `_buildBody` only; the scroll view absorbs the extra 8/20dp.

## Acceptance
- [ ] Phone 375px and desktop 1200px: gap between the activity block and the Practice Modes heading equals the gap before Additional Modes within 2dp
- [ ] No overflow; all sections still scroll
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
