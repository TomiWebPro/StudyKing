# ReadinessScorer days-since-attempt uses elapsed 24h periods, not calendar days, across DST

Status: claimed by sk-fixer at 2026-10-14T16:18:05Z
## Severity

Low — the day count is normalized by 30 and clamped, so a
1-day error moves a question's readiness score by at most
~0.007 points; only near-tie ordering is affected. Real bug
of the same class the repo has fixed in 8+ other files.

## Affected area

`lib/features/practice/services/readiness_scorer.dart` — the
scorer that ranks questions for practice sessions
(`PracticeSessionScreen`, topic-detail "Practice" button,
mistake-redo ordering).

## Description

`_computeScore` computes the age of a question's last attempt
with elapsed-time truncation:

```dart
final daysSinceLastAttempt =
    now.difference(questionMastery.lastAttempt).inDays.toDouble();
final daysNorm = (daysSinceLastAttempt / 30.0).clamp(0.0, 1.0);
score += daysNorm * daysSinceLastAttemptWeight;
```

`difference().inDays` truncates elapsed hours to whole 24h
periods. A DST spring-forward makes one calendar day only 23h
long, so a 1-calendar-day gap can be 23 elapsed hours and
`inDays == 0` — the question is treated as if it were
attempted today, underweighting its review priority.

This is the same bug class already fixed in
`MasteryCalculationService`, `StudentIdService`,
`EngagementScheduler`, the adherence providers, the session
repository, the daily-activity heatmap, the mastery progress
card, and the ISO-week calculator (all use a UTC-normalized
`_calendarDayDiff`; see git log). This file was missed.

## Steps to reproduce

1. Answer a question at 23:59:59 on the day before a
   spring-forward transition.
2. Run practice-session question selection the next day.
3. Inspect the scored question's `daysSinceLastAttempt`
   component.

## Expected vs Actual

- Expected: the gap is 1 calendar day → `daysNorm == 1/30`,
  so the question carries a small stale-attempt penalty.
- Actual: the elapsed span is under 24h → `inDays == 0` →
  `daysNorm == 0`, identical to a question answered seconds
  ago. The question ranks below equally-urgent questions that
  were attempted on a normal (24h) day yesterday.

## Code analysis

- `lib/features/practice/services/readiness_scorer.dart:212`
  — `_computeScore` uses `now.difference(...).inDays`.
- Correct pattern already in-repo: `_calendarDayDiff` in
  `lib/core/services/student_id_service.dart:12`,
  `lib/core/services/mastery_calculation_service.dart:9`,
  `lib/core/services/engagement_scheduler.dart:50`,
  `lib/features/planner/providers/adherence_providers.dart:16`
  (UTC-normalized `DateTime.utc(a.year, a.month, a.day)` diff).

## Suggested approach

Add the same `_calendarDayDiff` helper (UTC-normalized
calendar-day difference) and use it for `daysSinceLastAttempt`
in `_computeScore`. Add a unit test in
`test/features/practice/services/readiness_scorer_test.dart`
that pins the calendar-day semantics: a question attempted at
23:59:59 yesterday (always < 24h elapsed, exactly 1 calendar
day) must score with `daysNorm == 1/30`, not 0.
