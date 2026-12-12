# No golden/visual tests integrated for top-level screens (planner, teaching, mentor, practice, lessons); flutter_to_image package built but unused
Status: claimed by sk-visual-builder at 2026-10-17T04:17:36Z (took over from flutter-builder, stale)
## Vision ref

`docs/vision_next_term.md` §1.1 (Integration into StudyKing):
> "At least one golden/visual test per top-level screen (dashboard, planner,
> teaching, mentor, practice, lessons) using the package."

`docs/vision_next_term.md` §1.2 (Acceptance criteria):
> "Finder issues must cite `file:line` of the untested screen/widget and
> propose the exact golden matrix to add."

## Closeness: DRIFTING

The `packages/flutter_to_image/` package itself is solid and CLOSE: it renders a
widget to PNG headlessly under `flutter test` with no network/GPU
(`packages/flutter_to_image/lib/src/renderer.dart:51`), supports locale/theme/size/text-scale
(`renderWidgetToImageResult` at `renderer.dart:79`), exposes a golden-matrix helper
(`packages/flutter_to_image/lib/src/golden_matrix.dart:25`), is wired as a path dependency in the root pubspec, and is unit-tested
(`packages/flutter_to_image/test/renderer_test.dart` — 12 tests covering sizes, locales, themes, pixelRatio, textScale).

However, **the package is never consumed by StudyKing itself**. A search of the entire
`test/` tree for `matchesGoldenFile`, `flutter_to_image`, `renderWidgetToPng`, and
`renderGoldenMatrix` returns **zero matches** — the package exists as a standalone
library with no golden tests in the application that needs them. The vision's
acceptance criterion ("at least one golden/visual test per top-level screen") is
unmet for 5 of the 6 required screens.

The two claimed issues `visual-dashboard-nav-card-golden-tests` and
`visual-summary-row-golden-tests` cover only two *widgets* on the dashboard screen
(and list `docs/development/visual-testing.md` as a step, which also does not yet exist).
They do **not** cover the planner, teaching, mentor, practice, or lessons screens, and
no other issue claims them.

We are getting closer on the package infra, but the integration gap — pixels the agent
can actually *see* for 5 of 6 top-level screens — remains MISSING.

## Severity

Major — the central mechanism the vision provides for agents to "see pixels to improve
pixels" (§1.1 "Agents need pixels to improve pixels") is unused; 5 of 6 top-level screens
have no visual regression guard, so overflow/contrast/RTL/locale regressions on those
screens are undetectable by any test.

## Affected area

`packages/flutter_to_image/` — built and self-tested but **not imported by any
`test/` file** in the StudyKing app.
0 matches for `matchesGoldenFile|flutter_to_image|renderWidgetToPng|renderGoldenMatrix`
across `test/`.
No `docs/development/visual-testing.md` exists (only `setup.md`, `conventions.md`,
`testing.md` are present in `docs/development/`).

Top-level screens with no golden test and no claimed issue:
- `lib/features/planner/presentation/planner_screen.dart:27` — `PlannerScreen`
- `lib/features/teaching/presentation/tutor_screen.dart:35` — `TutorScreen`
- `lib/features/mentor/presentation/mentor_screen.dart:28` — `MentorScreen`
- `lib/features/practice/presentation/screens/practice_screen.dart:84` — `PracticeScreen`
- `lib/features/lessons/presentation/lesson_list_screen.dart:17` — `LessonListScreen`

## Student impact

A real student opens the planner on a 7-inch tablet, or switches the app to Spanish on
the lessons screen, or views the mentor chat in dark mode on desktop. None of these
render paths have a golden image, so a layout overflow (e.g. a truncated roadmap label
at 375px), a stale-l10n string after locale switch, or a contrast violation in dark
theme ships silently — the student sees degraded UI with no test catching it, and agents
have no pixels to optimise.

## Steps to reproduce

1. `grep -rn "matchesGoldenFile\|flutter_to_image\|renderWidgetToPng" test/`
2. Observe: no hits — the package is unused by any StudyKing test.
3. `ls docs/development/visual-testing.md`
4. Observe: file does not exist.
5. `grep -rn "class.*Screen extends" lib/features/{planner,teaching,mentor,practice,lessons}/`
6. Observe: 5 top-level screens exist with no golden test claiming them.

## Expected per vision vs Actual

- **Expected:** Each top-level screen (planner, teaching, mentor, practice, lessons)
  has at least one golden test that renders the screen via `flutter_to_image`
  `renderWidgetToPng` across the matrix: locales `en`/`es`, widths 375 (phone)/1200
  (desktop), light/dark theme, with a `test/goldens/<screen>_<locale>_<width>_<theme>.png`
  convention; plus `docs/development/visual-testing.md` documenting the workflow.
- **Actual:** 0 golden tests exist in `test/`; the package is unused; no visual-testing
  doc. Only 2 dashboard widgets are covered by claimed (in-progress) issues.

## Code analysis

- `packages/flutter_to_image/lib/flutter_to_image.dart:1-9` — package export barrel.
- `packages/flutter_to_image/lib/src/renderer.dart:51` — `renderWidgetToPng` (the API
  StudyKing tests should call).
- `packages/flutter_to_image/lib/src/golden_matrix.dart:25` — `renderGoldenMatrix` helper.
- `packages/flutter_to_image/test/renderer_test.dart:1-189` — package's own tests; proves
  the renderer works but nothing in the app consumes it.
- `pubspec.yaml:83-84` — `flutter_to_image: path: packages/flutter_to_image` (dependency
  declared but the API is never imported in `test/`).
- `lib/features/planner/presentation/planner_screen.dart:27` — `PlannerScreen` class.
- `lib/features/teaching/presentation/tutor_screen.dart:35` — `TutorScreen` class.
- `lib/features/mentor/presentation/mentor_screen.dart:28` — `MentorScreen` class.
- `lib/features/practice/presentation/screens/practice_screen.dart:84` — `PracticeScreen` class.
- `lib/features/lessons/presentation/lesson_list_screen.dart:17` — `LessonListScreen` class.

## Solidification criteria

For each of the 5 screens (planner, teaching, mentor, practice, lessons): a golden test
under `test/features/<feature>/presentation/` renders the screen with `flutter_to_image`
`renderWidgetToPng` across the locale (en/es) × width (375/1200) × theme (light/dark)
matrix and asserts via `matchesGoldenFile` against `test/goldens/`. A `test/goldens/.gitignore`
(committing golden presence, not 100MB PNGs) and `docs/development/visual-testing.md`
document the regeneration workflow (`--update-goldens`), CI thresholds, and accessibility
checks (contrast, ≥48dp touch targets, semantics labels). Per AGENTS.md, no Hive I/O in the
visual tests — inject `fixedStudentId` + hand-written fakes. Running
`flutter test test/features/.../widgets/` and `test/integration/` exercises the new goldens
with zero image regressions.
