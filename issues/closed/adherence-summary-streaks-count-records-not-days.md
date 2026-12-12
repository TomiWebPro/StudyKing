# Adherence summary streaks count records, not calendar days — `currentStreak` undercounts, `bestStreak` overcounts

Status: claimed by opencode-agent at 2026-10-14T06:29:02Z
**Severity:** Medium — user-facing stats are wrong: a 5-day streak ending
yesterday reports `currentStreak = 1`, and a single day with two good
sessions reports `bestStreak = 2`.

**Affected area:** Planner — `lib/features/planner/providers/adherence_providers.dart`
(`adherenceSummaryProvider`).

## Description

Adherence records are created **per finished session**
(`PersonalLearningPlanService.recordDailyAdherence` builds a new
`PlanAdherenceModel` on every session completion), so a day can have
several records and inactive days have none. `adherenceSummaryProvider`
forgets that and treats records as days:

1. **`currentStreak` undercounts** (lines 56-71): the continuation test
   `daysDiff == currentStreak` is only correct when the newest good record
   is *today* (`daysDiff == 0`). When the newest good day is yesterday
   (`daysDiff == 1`, the common morning state before any session), the
   loop accepts it (`currentStreak = 1`) and then breaks on the next
   record: a record from 2 days ago has `daysDiff == 2 != 1`. A 5-day
   streak ending yesterday reports as **1**. Likewise, two good records on
   the same day (two sessions) break the walk: the second record has
   `daysDiff == 0 != 1`.
2. **`bestStreak` counts consecutive records, not consecutive days**
   (lines 73-83): the loop ignores dates entirely. Two good sessions in
   one day inflate the streak to 2, and a gap day does not break the run
   (good Mon, nothing Tue, good Wed → `bestStreak = 3`).
3. **Day summary stats count records** (lines 39-46): `totalDays =
   records.length`, `completedDays`/`lowAdherenceDays` filter records, and
   `averageAdherence` folds over records — so a two-session day is counted
   twice and weighted double in the average.

The same record-vs-day conflation was fixed in the mentor agent tool
(`get_adherence_trends_tool.dart`, closed issue
`adherence-trends-tool-counts-records-as-days`) but **not** in this
provider. The closed issue `adherence-best-streak-inflated-by-current-streak`
only fixed the shared `tempStreak` reset (line 73); the walk logic and the
record-based best-streak loop remain wrong.

## Steps to reproduce

1. Complete sessions on 5 consecutive days, with no session today yet.
2. Open the planner adherence summary (`adherenceSummaryProvider`).
3. Separately: complete two sessions (two records) on a single day and
   read `bestStreak`/`totalDays`.

**Expected vs Actual**

- **Expected:** `currentStreak = 5` for the 5-day streak ending yesterday;
  `currentStreak = 2` for yesterday + two sessions today; `bestStreak = 1`
  and `totalDays = 1` for two sessions on one day; `bestStreak = 1` for a
  good day, a gap day, then a good day.
- **Actual:** `currentStreak = 1`, `currentStreak = 1`, `bestStreak = 2` /
  `totalDays = 2`, and `bestStreak = 2` respectively.

## Code analysis

- `lib/features/planner/providers/adherence_providers.dart:39-46` —
  `totalDays`, `completedDays`, `lowAdherenceDays`, `averageAdherence`
  computed over records, not distinct days.
- `lib/features/planner/providers/adherence_providers.dart:56-71` —
  current-streak walk: `daysDiff == currentStreak` continuation test assumes
  one record per day starting today; breaks when the anchor day is yesterday
  or when a day has multiple records.
- `lib/features/planner/providers/adherence_providers.dart:73-83` —
  best-streak loop counts records; dates never consulted, so same-day
  duplicates inflate it and gap days do not reset it.
- Root cause of record/day mismatch:
  `lib/features/planner/services/personal_learning_plan_service.dart:579-620`
  (`recordDailyAdherence` creates one record per session) wired via
  `lib/core/services/plan_adherence_orchestrator.dart:264-282`.

## Suggested approach

Group records by `record.date.dateOnly` first, derive one per-day adherence
value per day (the day's mean score, matching the existing `weeklyTrend`
computation at lines 86-100), then:

1. Compute `totalDays`/`completedDays`/`lowAdherenceDays`/`averageAdherence`
   from the per-day values.
2. Walk the sorted distinct days backwards for `currentStreak`, anchoring on
   the first accepted day's offset (`daysDiff` of that day) and requiring
   each older day to satisfy `daysDiff == anchorOffset + currentStreak` and
   `daysDiff <= 1` for the anchor.
3. Compute `bestStreak` over consecutive *days* (`day.difference(prevDay).inDays
   == 1`), not consecutive records.

Add unit tests in `test/features/planner/providers/adherence_providers_test.dart`:
5-day streak ending yesterday → `currentStreak == 5`; yesterday + two
sessions today → `currentStreak == 2`; two sessions on one day →
`bestStreak == 1` and `totalDays == 1`; good day / gap day / good day →
`bestStreak == 1`.
