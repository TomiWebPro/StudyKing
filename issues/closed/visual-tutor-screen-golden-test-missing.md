# No golden/visual test for TutorScreen — teaching-mode layout overflow unguarded

Status: claimed by sk-vision-solidifier at 2026-10-17T09:11:36Z
## Vision ref

`docs/vision_next_term.md` §1.1 (Integration into StudyKing):
> "At least one golden/visual test per top-level screen (dashboard, planner,
> teaching, mentor, practice, lessons) using the package."

`docs/vision_next_term.md` §1.2 (Acceptance criteria):
> "Finder issues must cite `file:line` of the untested screen/widget and
> propose the exact golden matrix to add."

## Closeness: MISSING

The `packages/flutter_to_image/` package is fully built and self-tested. Golden tests
now exist for `MentorScreen` (`test/features/mentor/presentation/mentor_screen_golden_test.dart`),
`LessonListScreen` (`test/features/lessons/presentation/lesson_list_screen_golden_test.dart`),
and two dashboard widgets (`DashboardNavCard`, `SummaryRow`). However, **no golden test
exists for `TutorScreen`** (`lib/features/teaching/presentation/tutor_screen.dart:35`).

The TutorScreen is one of the six top-level screens required by §1.1. It renders the
live teaching conversation UI — a complex layout with message bubbles, exercise input,
and adaptive pacing indicators. Its existing widget test
(`test/features/teaching/presentation/tutor_screen_test.dart`) only asserts structural
widget presence and text matches, never pixels. A real student using the tutor on a
narrow phone during a lesson has no visual regression guard for overflow in the message
list, stale l10n after a locale switch, or dark-mode contrast regressions in the chat
 bubbles.

We are getting closer on golden coverage (4 of 6 screens), but the teaching screen
remains without pixel-level testing.

## Severity

Medium — teaching-mode layout overflow and locale/theme regressions during live lessons
are undetectable by any automated test; agents have no pixels to optimize for this
core teaching screen.

## Affected area

- `lib/features/teaching/presentation/tutor_screen.dart:35` — `TutorScreen` class, no golden test.
- `test/features/teaching/presentation/tutor_screen_test.dart` — existing widget tests only assert structure.
- `packages/flutter_to_image/` — package is built but not consumed for this screen.
- `docs/development/visual-testing.md` — documents the golden matrix workflow but has no teaching entry.

## Student impact

A student starts a lesson in Spanish on a small phone. The message bubble text overflows,
or dark-mode chat bubbles have insufficient contrast. No test catches this because no
golden exists for the TutorScreen. The student experiences degraded readability during
what should be their core learning interaction.

## Steps to reproduce via journey

1. Student starts a teaching session on "fractions."
2. Switch locale to Spanish (es).
3. Switch to dark theme.
4. Observe: no golden file exists to catch layout overflow in the message list, stale
   l10n, or contrast issues in the chat UI.

## Expected per vision vs Actual

- **Expected:** A golden test at
  `test/features/teaching/presentation/tutor_screen_golden_test.dart` renders `TutorScreen`
  via `flutter_to_image` `renderWidgetToPng` across the matrix (locales `en`/`es`, widths
  375/1200, light/dark) and asserts via `matchesGoldenFile` against
  `test/goldens/tutor_screen_<locale>_<width>_<theme>.png`.
- **Actual:** No such golden test exists; only structural widget tests in
  `tutor_screen_test.dart`.

## Code analysis (file:line)

- `lib/features/teaching/presentation/tutor_screen.dart:35` — `TutorScreen` class, the screen under test.
- `test/features/teaching/presentation/tutor_screen_test.dart:1` — existing widget tests (no golden/pixel assertions).
- `packages/flutter_to_image/lib/src/renderer.dart:51` — `renderWidgetToPng` API the test should call.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:25` — `renderGoldenMatrix` helper.
- `docs/development/visual-testing.md` — documents the golden matrix convention.

## Solidification criteria

A `test/features/teaching/presentation/tutor_screen_golden_test.dart` file renders
`TutorScreen` with `flutter_to_image` `renderWidgetToPng` across the locale (en/es) ×
width (375/1200) × theme (light/dark) matrix and asserts via
`matchesGoldenFile` against `test/goldens/tutor_screen_<locale>_<width>_<theme>.png`. Uses
`fixedStudentId` + hand-written fakes (e.g. from `test/features/teaching/presentation/`
test helpers) per AGENTS.md (no Hive I/O). Running
`flutter test test/features/teaching/presentation/` exercises the new goldens with zero
image regressions.
