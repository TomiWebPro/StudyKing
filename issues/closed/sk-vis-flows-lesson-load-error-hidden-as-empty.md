# Lesson list hides load failures behind the "no lessons" empty state

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: flows
Screenshots:
- build/screenshots/20261212-035849-9ad3b224/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261212-035849-9ad3b224/lessons_error_en_375_light.png (375px phone, shared Lessons error surface)
- build/screenshots/20261212-035849-9ad3b224/lesson_list_en_1200_light.png (1200px desktop)
Source:
- lib/features/lessons/presentation/lesson_list_screen.dart (_LessonListScreenState._loadLessons, ~line 41)
- lib/features/practice/presentation/screens/practice_screen.dart (_loadSubjects, ~line 152; reference implementation)

## Current
`lesson_list_en_375_light.png` renders the lesson list normally, but `_loadLessons` only handles
*thrown* exceptions. `LessonRepository.getAll()` returns `Result<List<Lesson>>`; on a failure
the screen does `final all = allResult.data ?? []` and never checks `allResult.isFailure`.
A failed load therefore falls through to `_lessons.isEmpty` and renders `EmptyStateWidget`
("No lessons yet, use the planner" + "Start AI Tutoring") - a storage/read error is shown to
the user as "you have no lessons", with no retry path. The shared Lessons error surface
(`lessons_error_en_375_light.png`, ErrorRetryWidget with a Retry button) is the established
treatment, and `PracticeScreen._loadSubjects` already implements it correctly with `_loadError`
+ `ErrorRetryWidget`.

## Proposed
Screen-level change in `LessonListScreen`:
- Add a `String? _loadError` field; in `_loadLessons`, branch on `allResult.isFailure`:
  set `_isLoading = false` and `_loadError = l10n.somethingWentWrong`, then return (do not
  overwrite `_lessons` with `[]`).
- In `build`, after the loading branch, render the shared `ErrorRetryWidget(message:
  l10n.somethingWentWrong, retryLabel: l10n.retry, onRetry: _retryLoadLessons)` inside the
  same centered/constrained padding the list uses, instead of `EmptyStateWidget`.
- Keep the existing empty state for a successful load that returns no lessons.
- Add `lesson_list_error_en_375_light` / `lesson_list_error_es_375_light` goldens (hand-written
  fake repo returning `Result.failure(...)`, per AGENTS.md) and a widget test asserting the
  retry button re-runs the load.

## Acceptance
- [ ] Phone 375px: a failed `lessonRepositoryProvider.getAll()` shows the ErrorRetryWidget (message + Retry), never the "No lessons yet" empty state; Retry re-runs `_loadLessons`.
- [ ] Desktop 1200px+: the error surface stays centered and constrained to `flowMaxWidth`; no overflow in `es`.
- [ ] A successful load with zero lessons still shows the existing EmptyStateWidget with the AI-tutoring action.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass; new error-state goldens committed.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
