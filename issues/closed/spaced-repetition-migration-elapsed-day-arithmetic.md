# SpacedRepetitionEngine.migrateFromLegacy day count uses elapsed 24h periods, not calendar days, across DST

Status: claimed by sk-fixer-inline at 2026-10-14T20:18:09Z
## Severity

Medium — every question migrated from legacy evaluation
data gets a mis-seeded SM-2 schedule (repetitions, ease
factor, interval, and next-review date) when the window
between now and the legacy next review spans a DST
spring-forward transition.

## Affected area

`lib/features/practice/services/spaced_repetition_engine.dart`
— `migrateFromLegacy` (lines 149-225), the migration path
wired through `QuestionEvaluationRepository.migrateFromLegacy`
and `MasteryGraphRepository.migrateFromLegacy`
(`lib/features/practice/data/repositories/question_evaluation_repository.dart:38`,
`lib/features/practice/data/repositories/mastery_graph_repository.dart:151`).

## Description

`migrateFromLegacy` buckets the time until the legacy next
review with elapsed-time truncation:

```dart
final daysUntilReview =
    legacyNextReview.difference(reviewTime).inDays;
```

`difference().inDays` truncates elapsed hours to whole 24h
periods. A DST spring-forward makes one calendar day only
23h long, so a 7-calendar-day window containing one
transition is 167 elapsed hours and `inDays == 6`; a
1-calendar-day window is 23 elapsed hours and `inDays == 0`.

The bucket then selects the wrong seeding branch:

- `daysUntilReview >= 7` (repetitions `max(3, totalAttempts)`,
  ease 2.5, interval = days) becomes the `>= 3` branch
  (repetitions `max(2, totalAttempts ~/ 2)`, ease 2.2,
  interval one day shorter).
- `daysUntilReview >= 1` (repetitions `max(1, totalAttempts ~/ 3)`,
  ease 2.0, 1-day interval) becomes the `else` branch
  (repetitions 0, default ease 2.5, no interval — next review
  = now, so the question is treated as never practiced).

Because `nextReview = reviewTime.add(initialInterval)`, the
migrated question also comes due up to a day early.

This is the same bug class the repo has already fixed in
`MasteryCalculationService`, `ReadinessScorer`,
`StudentIdService`, `EngagementScheduler`, the adherence
providers, the session repository, the daily-activity heatmap,
the mastery progress card, the ISO-week calculator, and the
pace adjustment (all use a UTC-normalized `_calendarDayDiff`;
see git log). This file was missed.

## Steps to reproduce

1. Have legacy evaluation data whose `nextReview` is 7
   calendar days in the future (same time of day), with a
   DST spring-forward inside the window.
2. Run the legacy migration
   (`QuestionEvaluationRepository.migrateFromLegacy`).
3. Inspect the seeded `QuestionSRData`.

## Expected vs Actual

- Expected: 7 calendar days → `>= 7` bucket → repetitions
  `max(3, totalAttempts)`, ease 2.5, 7-day interval, next
  review 7 calendar days out.
- Actual: 167 elapsed hours → `inDays == 6` → `>= 3` bucket
  → repetitions `max(2, totalAttempts ~/ 2)`, ease 2.2,
  6-day interval, next review 6 days out. For a 1-calendar-day
  window (23 elapsed hours) it is worse: `inDays == 0` → the
  question is seeded as never practiced (repetitions 0, due
  immediately).

Verified with a standalone script:
`reviewTime 2026-03-27 12:00`, `legacyNextReview 2026-04-03 11:00`
(7 calendar days, 167h elapsed): raw `inDays = 6`, calendar
days = 7. `2026-03-27 12:00` → `2026-03-28 11:00` (1 calendar
day, 23h elapsed): raw `inDays = 0`, calendar days = 1.

## Code analysis

- `lib/features/practice/services/spaced_repetition_engine.dart:164-165`
  — `daysUntilReview` computed with elapsed-time `difference().inDays`.
- Correct pattern already in-repo: `_calendarDayDiff` in
  `lib/features/practice/services/readiness_scorer.dart:16`,
  `lib/core/services/mastery_calculation_service.dart:12`,
  `lib/core/services/student_id_service.dart:15`
  (UTC-normalized `DateTime.utc(a.year, a.month, a.day)` diff).

## Suggested approach

Add the same private `_calendarDayDiff` helper (UTC-normalized
calendar-day difference) to `SpacedRepetitionEngine` and use it
for `daysUntilReview` in `migrateFromLegacy`. Add unit tests in
`test/features/practice/services/spaced_repetition_engine_test.dart`
(the placement-table location for this file) under the existing
`SpacedRepetitionEngine.migrateFromLegacy` group, covering a
spring-forward-like 23h span at the `>= 7` and `>= 1` bucket
boundaries (e.g. review 2026-03-27 12:00, legacy next review
2026-04-03 11:00 must seed the `>= 7` branch; 2026-03-28 11:00
must seed the `>= 1` branch).
