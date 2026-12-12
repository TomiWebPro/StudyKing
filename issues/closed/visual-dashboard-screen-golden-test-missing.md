# No golden/visual test for full DashboardScreen — screen-level layout overflow unguarded

Status: claimed by sk-solidifier at 2026-10-18T09:41:48Z
## Vision ref

`docs/vision_next_term.md` §1.1 (Integration into StudyKing):
> "At least one golden/visual test per top-level screen (dashboard, planner,
> teaching, mentor, practice, lessons) using the package."

`docs/vision_next_term.md` §1.2 (Acceptance criteria):
> "Finder issues must cite `file:line` of the untested screen/widget and
> propose the exact golden matrix to add."

## Closeness: MISSING

The `packages/flutter_to_image/` package is fully built and self-tested. Golden tests
now exist for two dashboard **widgets** (`DashboardNavCard`
at `test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart` and
`SummaryRow` at `test/features/dashboard/presentation/widgets/summary_row_golden_test.dart`),
plus `MentorScreen` and `LessonListScreen`. However, **no golden test exists for the full
`DashboardScreen`** (`lib/features/dashboard/presentation/dashboard_screen.dart`).

`DashboardScreen` is one of the six top-level screens required by §1.1. It composes
multiple widgets (summary row, mastery progress card, weak areas, topic breakdown,
weekly chart, plan adherence, badges, export section) into a scrollable column. Its
existing widget test (`test/features/dashboard/presentation/dashboard_screen_test.dart`)
asserts structural widget presence and text content, but never renders pixels. A real
student viewing the full dashboard on a tablet after switching to Spanish + dark theme
has no visual regression guard for overflow in the topic breakdown section, stale l10n
in the summary row, or contrast regressions in the weekly activity heatmap.

We are getting closer on golden coverage (4 of 6 screens), but the dashboard screen
itself — the student's primary landing page — remains without pixel-level testing.

## Severity

Medium — dashboard overflow and locale/theme regressions on the student's primary
landing screen are undetectable by any automated test; agents have no pixels to optimize.

## Affected area

- `lib/features/dashboard/presentation/dashboard_screen.dart:1` — `DashboardScreen` class, no golden test.
- `test/features/dashboard/presentation/dashboard_screen_test.dart` — existing widget tests only assert structure (no golden/pixel).
- `packages/flutter_to_image/` — package is built; golden tests exist for sub-widgets but not the full screen.
- `docs/development/visual-testing.md` — documents the golden matrix workflow.

## Student impact

A student opens the dashboard every morning. After switching to Spanish + dark theme,
text in the mastery progress card overflows its container, or the weekly activity
heatmap loses contrast. No test catches this because no golden exists for the full
DashboardScreen — only for its sub-widgets. The student sees degraded UI on their
primary landing screen with no test to flag it.

## Steps to reproduce via journey

1. Student opens the app and lands on Dashboard.
2. Switch locale to Spanish (es).
3. Switch to dark theme.
4. Scroll to the topic breakdown and adherence sections.
5. Observe: no golden file exists to catch multi-widget layout overflow, stale l10n,
   or contrast issues across the composed dashboard.

## Expected per vision vs Actual

- **Expected:** A golden test at
  `test/features/dashboard/presentation/dashboard_screen_golden_test.dart` renders
  `DashboardScreen` via `flutter_to_image` `renderWidgetToPng` across the matrix (locales
  `en`/`es`, widths 375/1200, light/dark) and asserts via `matchesGoldenFile` against
  `test/goldens/dashboard_screen_<locale>_<width>_<theme>.png`.
- **Actual:** Only sub-widget goldens exist (`dashboard_nav_card`, `summary_row`). No
  full-screen golden test exists.

## Code analysis (file:line)

- `lib/features/dashboard/presentation/dashboard_screen.dart:1` — `DashboardScreen` class, the screen under test.
- `test/features/dashboard/presentation/dashboard_screen_test.dart:1` — 1388-line widget test, no golden assertions.
- `packages/flutter_to_image/lib/src/renderer.dart:51` — `renderWidgetToPng` API.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:25` — `renderGoldenMatrix` helper.
- `test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart` — existing sub-widget golden (template for full-screen).
- `test/features/dashboard/presentation/widgets/summary_row_golden_test.dart` — existing sub-widget golden.

## Solidification criteria

A `test/features/dashboard/presentation/dashboard_screen_golden_test.dart` file renders
the full `DashboardScreen` with `flutter_to_image` `renderWidgetToPng` across the locale
(en/es) × width (375/1200) × theme (light/dark) matrix and asserts via
`matchesGoldenFile` against `test/goldens/dashboard_screen_<locale>_<width>_<theme>.png`. Uses
`fixedStudentId` + hand-written fakes per AGENTS.md (no Hive I/O). Running
`flutter test test/features/dashboard/presentation/` exercises the new goldens with zero
image regressions.
