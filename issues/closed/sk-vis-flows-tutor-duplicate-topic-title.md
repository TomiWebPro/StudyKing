# Tutor screen renders the topic title twice (AppBar + progress header)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/teaching/presentation/tutor_screen.dart (`AppBar(title: Text(widget.topicTitle))`, ~line 898; `LessonProgressBar` usage ~line 968)
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (`LessonProgressBar`, header `Row` with `Semantics(header: true, child: Text(topicTitle))`, ~lines 47–70)

## Current

The same topic title is painted twice, stacked: OCR of the 375 golden finds "Algebra" at y=37..79 px (AppBar) and again at y=145..172 px in the progress header ("Algebra 45 min remaining") - about 54 logical px apart. At 1200 the two occurrences are at y=37 and y=169. The inner one is also wrapped in `Semantics(header: true)`, so assistive tech announces two identical headings. The only unique content in the progress header is the right-aligned remaining-time counter.

## Proposed

Widget-level: keep the AppBar title (it is the navigation context) and remove `topicTitle` from `LessonProgressBar`'s header row, leaving the remaining-time label right-aligned (e.g. `Row(children: [Spacer(), Text(remaining)])` or keep `Expanded` with an empty child). Alternatively pass a phase-specific label instead of the topic. No layout change to the progress track below.

## Acceptance

- [ ] Phone 375px: exactly one "Algebra" rendered above the message list (OCR count == 1), en and es, light and dark; "45 min remaining" / "45 min restantes" still right-aligned in the progress strip
- [ ] Desktop 1200px+: same single title; progress bar height unchanged; no new overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate `tutor_screen` goldens)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
