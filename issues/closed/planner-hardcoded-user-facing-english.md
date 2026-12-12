# Planner: hardcoded user-facing English strings across 7 planner files
Status: claimed by ling-agent at 2026-10-12T09:56:41Z

## Severity
Medium — Spanish/French/German locale users see English text in planner screens, dialogs, snack bars and cards.

## Affected area
Planner — widgets and providers under `lib/features/planner/`

## Description
AGENTS.md i18n conventions require user-facing strings to be localized (the "en invariant" exemption is only for **LLM-facing** strings). The planner feature has ~10 hardcoded English user-facing strings rendered directly in the UI, each inconsistent with localized siblings in the same file:

| Location | Hardcoded string | Rendered via |
|---|---|---|
| `planner/providers/planner_providers.dart:670` | `'Subject already in plan'` | `state.error` → `Text(state.error!)` (`study_plan_tab.dart:427`) |
| `planner/providers/planner_providers.dart:686` | `'Subject added to plan'` | `state.successMessage` → `SnackBar` (`planner_screen.dart:237`) |
| `planner/presentation/widgets/syllabus_progress_card.dart:126` | `'No progress yet'` | `Text(...)` |
| `planner/presentation/widgets/syllabus_progress_card.dart:155-156` | `'You haven't practiced ${goal.subjectTitle} yet. Start by uploading materials or scheduling a lesson.'` | `Text(...)` |
| `planner/presentation/widgets/lesson_booking_sheet.dart:317-318` | `'Move ${widget.topicTitle} lesson from $oldTime to $newTime?\n\nThis will update your schedule.'` | reschedule-confirmation `AlertDialog` content |
| `planner/presentation/widgets/pace_adjustment_card.dart:84` | `'→ Estimated finish: ${...}'` | `Text(...)` |
| `planner/presentation/widgets/roadmap_card.dart:27` | `', +${topicIds.length - 2} more'` | topic-names summary `Text` |
| `planner/presentation/widgets/plan_summary_card.dart:58` | `'${syllabusGoals!.length} subjects'` | `Text(...)` |
| `progress_overlay_widget.dart:62,66` | `'${l10n.planned}: ${...} min'` / `'${l10n.actual}: ${...} min'` | `Text(...)` — hardcoded ` min` suffix |

Context showing these are outliers, not deliberate: sibling code in the same files is localized — e.g. `planner_providers.dart` uses `l10n.failedToAdjustPlan`/`l10n.failedToAddSubjectToPlan` (`:656,:664,:693`) for other outcomes of the very same methods; `syllabus_progress_card.dart:127` uses `l10n.mastered` one line away from `'No progress yet'`; `lesson_booking_sheet.dart:315` uses `l10n.rescheduleLesson` for the dialog title while the dialog content is hardcoded; `plan_summary_card.dart:54` uses `l10n.planSummary`. The `', +N more'` suffix has an existing generated key (`andMoreCount`, per the open `low-mastery-notification-hardcoded-and-more-suffix.md` finding that the key exists but is unused). Project precedent for filing these as bugs: closed `scanner-hardcoded-strings.md` and closed `hardcoded-user-facing-strings-insights-card-import-feedback-canvas-slides.md`.

Note: `pace_adjustment_card.dart:84` is referenced by the open `pace-adjustment-card-slider-frozen-on-drag.md` only as the place where "Estimated finish" is computed; the hardcoded-English defect itself is not covered by any open issue.

## Steps to reproduce
1. Set the app language to Spanish (Profile → language).
2. In the planner: add a subject that is already in the plan (error snack bar), add a new subject (success snack bar), open a syllabus progress card with no mastered topics, open the lesson booking sheet and trigger a reschedule confirmation, open the pace card, roadmap card, plan summary card, or today-progress overlay.

**Expected vs Actual**

- **Expected:** all strings render in the selected locale via `AppLocalizations`.
- **Actual:** the listed strings render in English regardless of locale.

## Code analysis
- `lib/features/planner/providers/planner_providers.dart:670` — `state.copyWith(error: 'Subject already in plan')`.
- `lib/features/planner/providers/planner_providers.dart:686` — `successMessage: 'Subject added to plan'`.
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:125-127` — `'No progress yet'` vs localized sibling `l10n.mastered` at `:127`.
- `lib/features/planner/presentation/widgets/syllabus_progress_card.dart:154-156` — two-sentence hardcoded English.
- `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart:316-319` — hardcoded dialog content.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:84` — `'→ Estimated finish: ...'`.
- `lib/features/planner/presentation/widgets/roadmap_card.dart:27` — `', +N more'`.
- `lib/features/planner/presentation/widgets/plan_summary_card.dart:58` — `'N subjects'`.
- `lib/features/planner/presentation/widgets/progress_overlay_widget.dart:62,66` — hardcoded `' min'` suffixes.
- Rendering: `lib/features/planner/presentation/planner_screen.dart:237` (snack bar), `lib/features/planner/presentation/widgets/study_plan_tab.dart:427` (error text).

## Suggested approach
Add ARB keys (en + es, regenerate l10n) for the plain sentences — e.g. `subjectAlreadyInPlan`, `subjectAddedToPlan`, `noProgressYet`, `subjectNotPracticedYet(subjectTitle)`, `moveLessonConfirm(topicTitle, oldTime, newTime)`, `estimatedFinish(date)`, `subjectsCount(count)` — and wire them in. Reuse the existing `andMoreCount` key for `roadmap_card.dart:27` and a minute-formatting helper for the ` min` suffixes in `progress_overlay_widget.dart` (e.g. an existing duration/`minutesValue`-style key, matching `lesson_booking_sheet.dart:168`'s `l10n.minutesValue`). Add widget tests asserting the rendered text equals the localized output for the `es` locale.
