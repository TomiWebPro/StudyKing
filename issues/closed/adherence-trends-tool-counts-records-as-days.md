# `get_adherence_trends` tool conflates adherence records with days — wrong aggregates fed to the LLM
Status: claimed by opencode-agent at 2026-10-11T22:55:59Z

**Severity:** minor
**Affected area:** Mentor agent tools — `lib/features/mentor/services/tools/get_adherence_trends_tool.dart`
**Reported by:** codebase audit (issue-finder)

## Description

The `get_adherence_trends` mentor-agent tool aggregates `PlanAdherenceModel`
records as if each record were one day. But adherence records are created
**per session completion**, not per day:
`PersonalLearningPlanService.recordDailyAdherence`
(`lib/features/planner/services/personal_learning_plan_service.dart:579-620`)
builds a brand-new model (unique id `adh_<millis>_<studentId>`, `date: today`)
on every call, and it is called from
`PlanAdherenceOrchestrator.recordActivity` on every finished session. So a
student who completes two sessions in a day produces **two records for the
same date**, and inactive days produce **no records at all**.

The tool then reports:

- `averageAdherence` — mean over records (`get_adherence_trends_tool.dart:63-64`),
  so a two-session day is weighted double;
- `lowAdherenceDays` — every low-scoring record mapped to its date string
  (`get_adherence_trends_tool.dart:66-69`), so the same date can appear twice
  and `lowAdherenceDays.length` (line 86) overcounts low days;
- `missedDays` — the number of zero-score **records** (line 71), not distinct
  zero-score days;
- `totalDays: records.length` (line 93) — the session count, not the day count;
- `weeklyAdherence` — `_computeWeeklyBuckets` (lines 104-119) chunks the
  date-sorted record list into groups of 7 consecutive **records**. With
  multiple records per day or inactive gaps, a "week" bucket spans ≠ 7
  calendar days and can straddle two calendar weeks, so the weekly averages
  the LLM quotes are wrong.

## Steps to reproduce

1. Complete two practice sessions on the same day, both with adherence < 0.5
   (e.g. study 5 of 60 planned minutes, twice).
2. Ask the mentor "How am I doing?" — the mentor agent calls
   `get_adherence_trends` (`lib/features/mentor/services/tools/get_adherence_trends_tool.dart:38-98`).
3. Inspect the returned map.

## Expected vs Actual

- **Expected:** `totalDays` = number of distinct dates with records;
  `lowAdherenceDays` holds distinct dates; `missedDays` counts distinct
  zero-score dates; `averageAdherence` weights each day once;
  `weeklyAdherence` buckets align to calendar weeks.
- **Actual:** `totalDays` = 2 for a single day; the same date is listed twice
  in `lowAdherenceDays`; `missedDays` = 2; the day counts double in the
  average; weekly buckets are 7-record chunks that mix calendar weeks.

## Code analysis

- `lib/features/mentor/services/tools/get_adherence_trends_tool.dart:63-64` —
  average computed over records, not distinct days.
- `lib/features/mentor/services/tools/get_adherence_trends_tool.dart:66-69` —
  `lowAdherenceDays` maps every low record to its date; duplicates possible.
- `lib/features/mentor/services/tools/get_adherence_trends_tool.dart:71` —
  `missedDays` counts zero-score records, not days.
- `lib/features/mentor/services/tools/get_adherence_trends_tool.dart:93` —
  `totalDays: records.length` reports the record count as days.
- `lib/features/mentor/services/tools/get_adherence_trends_tool.dart:104-119` —
  `_computeWeeklyBuckets` groups 7 consecutive records, not calendar weeks.
- `lib/features/planner/services/personal_learning_plan_service.dart:579-620` —
  `recordDailyAdherence` creates a new record per session (root cause of the
  record/day mismatch).
- `lib/core/services/plan_adherence_orchestrator.dart:264-282` —
  `recordActivity` → `recordDailyAdherence` wiring (one record per session).

## Suggested approach

Group records by `m.date.dateOnly` before aggregating:

1. Build `Map<DateTime, List<PlanAdherenceModel>> byDay`; derive per-day
   adherence (e.g. `sum(actual)/sum(planned)` or the day's latest record) and
   use the per-day values for `averageAdherence`, `lowAdherenceDays`
   (distinct dates), `missedDays` (distinct zero-score dates) and
   `totalDays` (`byDay.length`).
2. Bucket `weeklyAdherence` by calendar week (group days by week-start date)
   instead of 7-record chunks, or rename/document the field if record-bucketing
   is intentional.
3. Add unit tests: two same-day records → `totalDays == 1`, no duplicate
   dates in `lowAdherenceDays`; records spanning a week boundary → buckets do
   not straddle two calendar weeks.
