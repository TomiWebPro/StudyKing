# Tutor lesson progress bar overflows at phone width / large text scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text)
Source:
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (stats Row ~lines 110-139, `_statChip` ~lines 205-228, section timeline Row ~lines 163-198)
- test/features/teaching/presentation/tutor_screen_golden_test.dart (comment documenting the overflow, ~lines 343-346)

## Current
At 375px the progress-bar stats row ("0 questions", "0 correct", "0%") already has no horizontal slack: OCR on the 2x PNGs puts the rightmost glyph at x=724/750 (en) and 725/750 (es), exactly on the 12dp content edge. Neither `_statChip`'s label `Text` nor the percent `Text` is wrapped in `Flexible`/`Expanded`, and the row is separated by a `Spacer`; at 2.0x text scale the labels double while the 14px icons stay fixed, so the Row overflows. The tutor golden test itself documents this: "the TutorScreen's LessonProgressBar Row overflows" at narrow phone widths / larger text scales. Spanish is longer ("0 preguntas", "0 correctas", "min restantes"), so es overflows first. No exported PNG captures the failing combination (the 2.0x golden is only rendered at 1200px), and the overflow indicator is not visible in the current PNGs, so the defect currently survives only as a suppressed exception.

## Proposed
Make the progress bar text-scale-safe at the widget level:
- Wrap each `_statChip` label in `Flexible` with `maxLines: 1, overflow: TextOverflow.ellipsis`, and make the chip's inner Row `mainAxisSize: MainAxisSize.min`.
- Replace the `Spacer()` with a fixed gap and put the percent `Text` in the same bounded layout, or lay the whole row out as `Wrap(spacing: 12, runSpacing: 4)`.
- Apply the same treatment to the section timeline Row (~163-198): `Expanded` around `section.title` with ellipsis, fixed gap before the duration label.

## Acceptance
- [ ] Phone 375px at 1.0x/1.5x/2.0x text, en and es: `LessonProgressBar` produces no RenderFlex overflow (`tester.takeException()` is null with the default error handler)
- [ ] Desktop 1200px+: current layout unchanged
- [ ] Section timeline with a long section title does not overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
