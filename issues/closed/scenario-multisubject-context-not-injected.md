# Mentor context injects global study time / daily cap but not per-subject breakdown

Status: claimed by sk-vision-solidifier at 2026-10-17T19:58:29Z
## Vision ref

`agent_must_read.md` §100 (multi-syllabus tracking):
> "The platform should allow student to learn and track from multiple syllabi simultaneously.
> Lessons are for one syllabus."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects (gap →
> context-enrichment issue)."

Dry-run-test `scenario_multisubject_juggling.md` (Tool/context audit):
> "Per-subject study time / streak — PARTIAL. `mentor_context_builder.dart:202-208` injects
> today's study time but not per-subject breakdown."
> "Daily study cap adherence per subject — NO."

## Closeness: MISSING

`MentorContextBuilder.buildContextPrompt()` injects **global** study time and daily cap —
`todayMinutes` (from `_getTodayStudyMinutes()` → `sessionRepository.getTodayDurationMs()`,
line 417-419) and `dailyCap` (from `SettingsService.getDailyCapMinutes()`, line 98). These
values span all subjects. There is **no per-subject study-time breakdown** and **no per-subject
daily cap** injected into the mentor context. A student juggling Physics + Chemistry + Math
cannot ask "How much time did I spend on Chemistry today?" and get a per-subject answer from
the mentor's context. The `vision-multi-subject-navigation-juggling-hard.md` (closed) issue
tracked the **dashboard UX** (truncated labels, unvirtualized lists, cross-subject
prerequisites) — this issue tracks the **mentor context injection** gap, a different layer.

## Severity

Medium — multi-subject students receive advice based on aggregated stats rather than per-subject
allocation. The mentor might say "you've studied 4 hours today" without distinguishing which
subject consumed that time, so pacing and wellbeing advice is coarse.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart` — `buildContextPrompt()` (lines 229-236)
  injects `todayMinutes` and `dailyCap` globally.
- `lib/core/services/study_progress_tracker.dart` or
  `lib/core/data/repositories/session_repository.dart` — may have per-subject aggregates but
  the context builder does not query them.
- `lib/core/services/settings_service.dart` — `getDailyCapMinutes()` returns a single global cap;
  no per-subject cap exists in the settings model.

## Description

- `MentorContextBuilder.buildContextPrompt()` line 97: `final todayMinutes = await _getTodayStudyMinutes();`
  → calls `sessionRepository.getTodayDurationMs()` (line 418) which returns **total** duration
  across all sessions for today, with no subject breakdown.
- Line 98: `final dailyCap = SettingsService.getDailyCapMinutes();` → returns a **global** cap;
  `SettingsService` has no per-subject cap field.
- Lines 229-236: the context buffer injects `'$bullet${l10n.mentorContextStudyTimeToday(todayMinutes)}'`
  and cap-exceeded/remaining lines — all global, no per-subject split.
- No `_getPerSubjectStudyTime()` or `_injectPerSubjectCapContext()` method exists. The mentor
  system prompt cannot tell the LLM which subject the student spent time on or which subject's
  cap is approaching.

## Student impact

A student studying IB Physics, IB Chemistry, and Math AA HL asks: "I spent way too long on
Physics today — how much time did I actually spend on each subject?" The mentor sees global
"4h 30m studied today, cap 3h remaining" but cannot break it down per subject. It cannot
advise "slow down on Physics, you still need time for Chemistry" because the per-subject
allocation is invisible.

## Steps to reproduce

1. Student has three active syllabi (Physics, Chemistry, Math).
2. Student studies Physics for 2 hours, Chemistry for 1 hour, Math for 1 hour (total 4h).
3. Open mentor chat and ask: "How much time did I spend on each subject today?"
4. Observe: the mentor context (`mentor_context_builder.dart:229-236`) only injects global
   `todayMinutes` (4h) and global `dailyCap`. No per-subject breakdown is available to the LLM.

## Expected per vision vs Actual

- **Expected:** The context builder queries `sessionRepository` for per-subject study time
  today and injects lines like "Physics: 2h 0m | Chemistry: 1h 0m | Math: 1h 0m." If per-subject
  caps exist, inject per-subject cap adherence.
- **Actual:** `mentor_context_builder.dart:229-236` injects only global `todayMinutes` and
  global `dailyCap`; no per-subject study-time or cap context is queried or injected.

## Code analysis (file:line)

- `lib/features/mentor/services/mentor_context_builder.dart:97` —
  `final todayMinutes = await _getTodayStudyMinutes();`
- `lib/features/mentor/services/mentor_context_builder.dart:98` —
  `final dailyCap = SettingsService.getDailyCapMinutes();`
- `lib/features/mentor/services/mentor_context_builder.dart:229-236` — global study-time +
  cap lines in the context buffer.
- `lib/features/mentor/services/mentor_context_builder.dart:417-420` —
  `_getTodayStudyMinutes()` calls `sessionRepository.getTodayDurationMs()` which returns total
  duration across all subjects.
- `lib/core/services/settings_service.dart` — `getDailyCapMinutes()` returns a single int; no
  per-subject cap field exists in the settings model.
- `lib/core/data/repositories/session_repository.dart` — no `getTodayDurationBySubject()` method
  consumed by the context builder.

## Solidification criteria

`MentorContextBuilder.buildContextPrompt()` injects a per-subject study-time breakdown
("Subject: Xh Ym" per active syllabus) into the mentor context. If per-subject daily caps
exist in `SettingsService`, cap adherence per subject is also injected. A unit test verifies
the context prompt contains per-subject time lines when the student has sessions across
multiple subjects.
