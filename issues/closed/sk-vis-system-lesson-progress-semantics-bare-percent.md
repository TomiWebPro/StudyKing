# Lesson progress bar announces a bare percentage with no subject

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
Source:
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (LessonProgressBar.build, Semantics ~line 79, percent Text ~lines 127-137)

## Current
The only accessible name of the lesson progress indicator is the percentage
itself: `Semantics(label: formatPercent(progress * 100, ...))`, rendered as
"0%" in `en` (see the "0%" next to "45 min remaining" in the tutor PNG). The
topic title above it is a separate header node and the phase indicator is
another node, so a screen-reader user hears "0%" with no indication that it is
lesson progress, which lesson, or how much time is left. The same percentage
is also painted as a plain `Text` in the stat row, so the value is announced
twice with no added context.

## Proposed
Accessibility scope (widget-level, no visual change):
- Give the progress bar a descriptive label, e.g.
  `Semantics(label: '${l10n.lessonProgress}: $percent')` using the existing
  `lessonProgress` ARB key ("Lesson Progress" / "Progreso de la Lección"),
  optionally including `topicTitle`.
- Wrap the trailing percent `Text` (lines 127-137) in `ExcludeSemantics` (or
  merge it into the bar's semantics) so the value is not announced twice.
- Keep the visual output pixel-identical; regenerate goldens only if the
  semantics tree changes rendering (it should not).

## Acceptance
- [ ] Phone 375px: semantics tree exposes one progress node labelled
      "Lesson Progress: <n>%" in `en` and "Progreso de la Lección: <n>%" in `es`.
- [ ] Desktop 1200px+: same label; no duplicate bare-percentage node.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (i18n via ARB, locale-aware `formatPercent`).
