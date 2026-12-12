# Practice dumps entire due queue into one session — no cap, no chunking, no count picker
Status: claimed by sk-vision-solidifier at 2026-10-16T23:17:20Z
## Vision ref

`agent_must_read.md` §87 (optimize for retention and mastery rather than simple completion) + §100 (nudge to keep learning whilst preventing overwork/stress).

## Closeness: DRIFTING

Selection ordering is sound (due + weak + readiness + variant dedup + difficulty reorder); session sizing is not. Every UI entry passes `questionCount = <all>.length`, so 2000 due = 2000-question session args. Only the agent tool and exam mode cap; the main UI path never does.

## Severity

Major — efficient/anti-overwork practice sizing broken.

## Affected area

- Practice session sizing

## Description

`_startSpacedRepetitionSession` sets `questionCount: dueQuestions.length` (`practice_screen.dart:530`); same `.length` pattern at `:313,406,490,601,885,749`. `_loadOrderedQuestions:212` / `_loadSrDueQuestions:236` `take(count)` where `count==len`. SR pre-sort earliest-first is correct but unbounded — 100 due → 100-question marathon. `PracticeSessionArgs.questionCount=10` default (`app_router.dart:61-77`) is dead because callers override with `.length`. `CreatePracticeSessionTool` caps via `take(questionCount)` (default 10) but the UI path doesn't use it. Only Exam has a count picker (`exam_session_screen.dart:728-753`).

## Student impact

A returning student with a big due backlog gets a marathon session instead of a bounded efficient set, directly contradicting retention-over-completion and anti-overwork mandates. Fatigue replaces efficiency.

## Steps to reproduce

1. Accumulate 200 due questions (break, backlog, or year-scale bank).
2. Tap Spaced Repetition → session args carry all 200 IDs with `questionCount=200`.
3. No count picker, no chunking, no "+N more" overflow — grind or abandon.

## Expected per vision vs Actual

- **Expected:** bounded sessions (user count picker 5/10/15/20/30, SR default cap + "+N more" overflow, chunked backlog plan).
- **Actual:** uncapped due-list → session; sizing optimal nowhere in UI.

## Code analysis (file:line)

- `lib/features/practice/presentation/screens/practice_screen.dart:285-322,364-416,418-501,510-543,556-611,693-781,864-898` all `.length` session starts; `:530` SR case.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:165-183,212,234-236` fallback scorer + `take(count==len)`.
- `lib/core/routes/app_router.dart:61-77` dead default 10.

## Solidification criteria

SR/weak/topic practice offers a count picker with a sane default cap; backlog shows "+N more" and schedules remainder across days; test feeds 200 due and asserts session size ≤ cap with overflow queued.
