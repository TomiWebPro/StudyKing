# Practice screen insets extra-mode cards and the "Your Subjects" header twice

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/flows-audit/practice_screen_en_375_light.png (375px phone)
- build/screenshots/flows-audit/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/flows-audit/practice_screen_es_1920_dark.png (1920px desktop, es, dark)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (SingleChildScrollView padding, ~lines 1333-1337; `_buildExtraModes` inner `Padding`, ~lines 1428-1429; `_buildSubjectSection` SectionHeader `Padding`, ~lines 1455-1457)

## Current
The practice scroll view already applies the screen gutter:
`ResponsiveUtils.centeredPadding(context, ResponsiveUtils.listPadding(context), ResponsiveUtils.flowMaxWidth)`.
On top of that, `_buildExtraModes()` wraps its card `Wrap` in a second
`Padding(padding: ResponsiveUtils.listPadding(context))`, and
`_buildSubjectSection()` wraps only the "Your Subjects" `SectionHeader` in the
same second padding, while the `SubjectPracticeCard`s right below it get none.

Result: three different left edges on one screen. The summary card, mode grid
and subject cards sit on the outer gutter; the extra-mode cards (Exam Mode,
Source Practice, At-Risk, Question Bank, Exam History) are inset once more; the
"Your Subjects" heading is indented relative to the subject cards it heads.
The step is 12px at 375px and 24-32px at 1200px+ (plus the centered extra).

## Proposed
Remove the inner horizontal `Padding` in `_buildExtraModes()` (keep the
`LayoutBuilder`/`Wrap`) and give the "Your Subjects" `SectionHeader` vertical
spacing only (`EdgeInsets.only(bottom: ...)`). The scroll view's padding then
becomes the single source of horizontal inset for every section.
Screen-level change in `practice_screen.dart`.

## Acceptance
- [ ] Phone 375px: left edge of extra-mode cards and "Your Subjects" header aligns with the summary card, mode grid and subject cards
- [ ] Desktop 1200px+: same single gutter for every section (no step between card columns)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
