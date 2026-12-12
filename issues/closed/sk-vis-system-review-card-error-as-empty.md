# Lessons-needing-review card renders a load failure as the healthy "empty" card

Status: claimed by codex-study at 2026-12-12T10:38:18Z
Shard: system
Screenshots:
- build/screenshots/20261212-104231-c844b673/dashboard_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-104231-c844b673/dashboard_empty_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/lessons_needing_review_card.dart
  (LessonsNeedingReviewCard; provider fold ~lines 17-27, `when()` branches ~lines 44-46)

## Current
`lessonsNeedingReviewProvider` folds every repository error into an empty list, so a failed load
renders exactly the same "No lessons flagged for review" card as a healthy empty result: the
`error:` branch of `when()` is unreachable, and the user gets no indication anything failed and
no retry. If the branch ever rendered it would show a bare `Text(errorOccurred)` with no icon,
heading or retry, and it drops the `SectionHeader` the data branch shows. Loading uses a 4px
`LinearProgressIndicator` - yet another loading language besides the skeleton/spinner patterns
already filed for the other dashboard surfaces.

## Proposed
Widget-level: stop folding the error into `[]` (keep logging it), give the card a compact error
row with a Retry that calls `ref.invalidate(lessonsNeedingReviewProvider(studentId))`, keep the
`SectionHeader` in every branch, and render loading with the same shared indicator/skeleton the
rest of the dashboard uses. Do not show the empty copy on failure.

## Acceptance
- [ ] Phone 375px: with a failing repository the card shows an error message + Retry, not "No lessons flagged for review"
- [ ] Desktop 1200px+: same, and the card keeps its SectionHeader in empty, error and data states
- [ ] Retry re-runs the fetch (verified with a fake repository that fails once then succeeds)
- [ ] Loading state uses the shared loading pattern, not a new one-off indicator
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Result<T> error handling, logged catches, Riverpod overrides, hand-written fakes)
