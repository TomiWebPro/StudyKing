# Tutor stats row ends with a bare, unlabeled "0%" that duplicates the progress bar

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: flows
Screenshots:
- build/screenshots/20261212-045618-3db98952/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-045618-3db98952/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261212-045618-3db98952/tutor_screen_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261212-045618-3db98952/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (stats `Wrap` ~lines 120-153; bare percent `ExcludeSemantics(Text(formatPercent(...)))` ~lines 139-151; progress bar `Semantics(value:)` ~lines 87-114)

## Current

Under the lesson progress bar the stats `Wrap` renders two labeled chips -
`[quiz icon] 0 questions`, `[check icon] 0 correct` - followed by a bare `0%` Text with
no icon or label (`tutor_screen_en_375_light.png`: the runs are x26-188, x216-349,
x376-403 px @2x, i.e. the last one is ~14 logical px wide). It is
`ExcludeSemantics`, so assistive tech does not announce it, while it visually duplicates
the value already shown by the progress bar directly above it (whose `Semantics` value is
the same percentage). Next to "0 correct" it also reads as a second, unexplained
correctness figure. At 2.0x it detaches onto its own line
(`tutor_screen_en_375x2.0_light.png`: x580-634), and the same happens in `es`.

## Proposed

Widget-level in `LessonProgressBar`: drop the standalone percent from the stats `Wrap`
(the bar plus its `Semantics(value:)` already convey progress), or, if the numeric
readout is wanted, render it as a labeled trailing element attached to the progress
track (e.g. `100%` at the end of the bar row) or as a third chip with its own icon and
label, consistent with the other two. Do not leave an unlabeled wrap child.

## Acceptance

- [ ] Phone 375px: the stats row contains only labeled elements at 1.0x/1.5x/2.0x, in en and es; the progress value remains exposed to semantics via the bar
- [ ] Desktop 1200px+: same at 1200; the two existing chips are unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
