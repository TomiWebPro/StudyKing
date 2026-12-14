# "No subjects yet" card shows while subjects are still loading

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-044909-3192fc78/planner_loading_en_375_light.png (375px phone)
- build/screenshots/20261214-044909-3192fc78/planner_loading_es_375_light.png (375px phone, es)
- build/screenshots/20261214-044909-3192fc78/planner_loading_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (StudyPlanTab, ~lines 48-50, ~69-94, ~407-449)

## Current
`StudyPlanTab` starts `_loadSubjects()` in `initState` but only tracks `_subjectsLoadFailed`; there is no loading flag. The build path shows the "No subjects yet / Add subject first / Create subject" card whenever `_allSubjects.isEmpty`, which is also true during the initial asynchronous load. The loading golden therefore shows a skeleton/progress placeholder at the top of the form, while the subject field area simultaneously claims the user has no subjects and pushes a "Create subject" CTA. On a failed load the same card renders underneath the `ErrorRetryWidget`, so the user sees both "failed to load subjects" and "you have no subjects" with two different actions.

## Proposed
Widget-level change in `StudyPlanTab`:
- Track a subject-load state (e.g. `bool _subjectsLoading = true` set before the `await`, cleared in `finally`; or an enum idle/loading/loaded/failed).
- While loading: replace the subject selector area with a lightweight loading placeholder (e.g. a disabled `DropdownButtonFormField` with a localized "Loading subjects…" hint, or a `LinearProgressIndicator` in the same slot). Do not show the "No subjects yet" card.
- On failure: show only `ErrorRetryWidget` in that slot (hide the empty-state card and the selector).
- On success with an empty list: show the existing "No subjects yet" card unchanged.
Keep the rest of the form layout untouched.

## Acceptance
- [ ] Phone 375px: planner_loading golden shows no "No subjects yet"/"Create subject" card; a loading placeholder occupies the subject slot.
- [ ] Desktop 1200px+: same behaviour.
- [ ] On subject-load failure only the retry surface is shown (no empty-state card beneath it).
- [ ] After loading with zero subjects, the existing empty-state card appears as today.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
