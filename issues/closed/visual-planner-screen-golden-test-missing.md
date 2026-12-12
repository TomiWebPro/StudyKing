# No golden/visual test for PlannerScreen — layout overflow and stale-l10n unguarded

Status: claimed by sk-visual-builder at 2026-10-17T22:15:55Z (took over from my-flutter-builder, stale)
## Vision ref

`docs/vision_next_term.md` §1.1 (Integration into StudyKing):
> "At least one golden/visual test per top-level screen (dashboard, planner,
> teaching, mentor, practice, lessons) using the package."

`docs/vision_next_term.md` §1.2 (Acceptance criteria):
> "Finder issues must cite `file:line` of the untested screen/widget and
> propose the exact golden matrix to add."

## Closeness: MISSING

The `packages/flutter_to_image/` package is fully built and self-tested, and
golden tests now exist for `MentorScreen` (`test/features/mentor/presentation/mentor_screen_golden_test.dart`),
`LessonListScreen` (`test/features/lessons/presentation/lesson_list_screen_golden_test.dart`),
and two dashboard widgets (`DashboardNavCard`, `SummaryRow`). However, **no golden test
exists for `PlannerScreen` itself** (`lib/features/planner/presentation/planner_screen.dart:27`).

The planner is one of the six top-level screens required by §1.1. Its existing widget test
(`test/features/planner/presentation/planner_screen_test.dart`) only asserts structural
widget presence (`findsOneWidget`, text matches) and never renders pixels. A real student
opening the planner on a 7-inch tablet at a narrow width has no visual regression guard
for layout overflow (roadmap labels truncating at 375px), stale l10n after a locale
switch, or dark-mode contrast regressions.

We are getting closer on the package infra (4 of 6 screens covered), but the planner
screen remains without pixel-level testing.

## Severity

Medium — planner screen layout overflow and locale/theme regressions are undetectable
by any automated test; agents have no pixels to optimize for this top-level screen.

## Affected area

- `lib/features/planner/presentation/planner_screen.dart:27` — `PlannerScreen` class, no golden test.
- `test/features/planner/presentation/planner_screen_test.dart` — existing widget tests only assert structure.
- `packages/flutter_to_image/` — package is built but not consumed for this screen.
- `docs/development/visual-testing.md` — documents the golden matrix workflow but has no planner entry.

## Student impact

A student opens the planner on a small tablet. A roadmap label truncates at 375px, or
Spanish text in dark mode has insufficient contrast. No test catches this because no
golden exists for the planner screen. The student sees degraded UI silently.

## Steps to reproduce via journey

1. Student navigates to Planner tab.
2. Switch locale to Spanish (es).
3. Switch to dark theme.
4. Observe: no golden file exists to catch layout overflow, stale l10n, or contrast issues.

## Expected per vision vs Actual

- **Expected:** A golden test at `test/features/planner/presentation/planner_screen_golden_test.dart`
  renders `PlannerScreen` via `flutter_to_image` `renderWidgetToPng` across the matrix
  (locales `en`/`es`, widths 375/1200, light/dark) and asserts via
  `matchesGoldenFile` against `test/goldens/planner_screen_<locale>_<width>_<theme>.png`.
- **Actual:** No such golden test exists; only structural widget tests in
  `planner_screen_test.dart`.

## Code analysis (file:line)

- `lib/features/planner/presentation/planner_screen.dart:27` — `PlannerScreen` class, the screen under test.
- `test/features/planner/presentation/planner_screen_test.dart:1` — existing widget tests (no golden/pixel assertions).
- `packages/flutter_to_image/lib/src/renderer.dart:51` — `renderWidgetToPng` API the test should call.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:25` — `renderGoldenMatrix` helper.
- `docs/development/visual-testing.md` — documents the golden matrix convention.

## Solidification criteria

A `test/features/planner/presentation/planner_screen_golden_test.dart` file renders
`PlannerScreen` with `flutter_to_image` `renderWidgetToPng` across the locale (en/es) ×
width (375/1200) × theme (light/dark) matrix and asserts via `matchesGoldenFile` against
`test/goldens/planner_screen_<locale>_<width>_<theme>.png`. Uses `fixedStudentId` + hand-written
fakes per AGENTS.md (no Hive I/O). Running `flutter test test/features/planner/presentation/`
exercises the new goldens with zero image regressions.
