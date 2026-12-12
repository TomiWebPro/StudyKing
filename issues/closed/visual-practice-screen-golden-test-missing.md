# No golden/visual test for PracticeScreen — layout overflow and stale-l10n unguarded

Status: claimed by sk-vision-solidifier at 2026-10-18T07:16:19Z (took over from builder-user, stale)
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
exists for `PracticeScreen`** (`lib/features/practice/presentation/screens/practice_screen.dart:84`).

The PracticeScreen is one of the six top-level screens required by §1.1. It renders the
spaced-repetition question interface — a layout with question text, answer input widgets,
SR2 scheduling controls, and mastery indicators. Its existing widget tests
(`test/features/practice/presentation/`) only assert structural widget presence and
text matches, never pixels. A real student using the practice screen on a narrow phone
or after switching to Spanish has no visual regression guard for layout overflow, stale
l10n, or dark-mode contrast regressions in the question/answer UI.

We are getting closer on golden coverage (4 of 6 screens), but the practice screen
remains without pixel-level testing.

## Severity

Medium — practice-screen layout overflow and locale/theme regressions are undetectable
by any automated test; agents have no pixels to optimize for this core learning screen.

## Affected area

- `lib/features/practice/presentation/screens/practice_screen.dart:84` — `PracticeScreen` class, no golden test.
- `test/features/practice/presentation/` — existing widget tests only assert structure.
- `packages/flutter_to_image/` — package is built but not consumed for this screen.
- `docs/development/visual-testing.md` — documents the golden matrix workflow but has no practice entry.

## Student impact

A student begins a practice session in Spanish on a small phone. A question's text
overflows its container, or dark-mode answer buttons have insufficient contrast. No test
catches this because no golden exists for the PracticeScreen. The student experiences
degraded readability and potential answer-input errors during what should be focused
practice.

## Steps to reproduce via journey

1. Student navigates to Practice tab and starts a question session.
2. Switch locale to Spanish (es).
3. Switch to dark theme.
4. Observe: no golden file exists to catch layout overflow in the question/answer area,
   stale l10n, or contrast issues.

## Expected per vision vs Actual

- **Expected:** A golden test at
  `test/features/practice/presentation/screens/practice_screen_golden_test.dart` renders
  `PracticeScreen` via `flutter_to_image` `renderWidgetToPng` across the matrix (locales
  `en`/`es`, widths 375/1200, light/dark) and asserts via `matchesGoldenFile` against
  `test/goldens/practice_screen_<locale>_<width>_<theme>.png`.
- **Actual:** No such golden test exists; only structural widget tests in
  `test/features/practice/presentation/`.

## Code analysis (file:line)

- `lib/features/practice/presentation/screens/practice_screen.dart:84` — `PracticeScreen` class, the screen under test.
- `test/features/practice/presentation/` — existing widget test files (no golden tests present).
- `packages/flutter_to_image/lib/src/renderer.dart:51` — `renderWidgetToPng` API the test should call.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:25` — `renderGoldenMatrix` helper.
- `docs/development/visual-testing.md` — documents the golden matrix convention.

## Solidification criteria

A `test/features/practice/presentation/screens/practice_screen_golden_test.dart` file
renders `PracticeScreen` with `flutter_to_image` `renderWidgetToPng` across the locale
(en/es) × width (375/1200) × theme (light/dark) matrix and asserts via
`matchesGoldenFile` against `test/goldens/practice_screen_<locale>_<width>_<theme>.png`. Uses
`fixedStudentId` + hand-written fakes per AGENTS.md (no Hive I/O). Running
`flutter test test/features/practice/presentation/` exercises the new goldens with zero
image regressions.
