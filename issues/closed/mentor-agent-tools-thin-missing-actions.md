# Mentor Agent Tools Thin; Missing Reschedule/Cancel/Pacing/Nudge Actions

**Severity:** major
**Affected area:** Mentor — Agent Action Loop (Plan/Schedule Accountability)
**Reported by:** codebase audit

## Description

Mentor tools are thin delegates with `{}`/minimal schemas; the agent can
promise plan/schedule actions it cannot execute. Missing: reschedule/cancel
lesson, pacing adjust, wellbeing/motivation actions, reminder/nudge sender,
progress export, voice/handwriting entry. `schedule_lesson` does unguarded
`DateTime.parse` on LLM date strings.

## Steps to reproduce

1. Ask mentor to reschedule/cancel a lesson or adjust pacing → no tool exists.
2. Ask to send a reminder → no nudge-sender tool.
3. Give a relative date ("tomorrow 5pm") → `DateTime.parse` throws.

## Expected behavior

Full action set matching mentor promises: schedule/reschedule/cancel,
pacing adjust, adherence-trend query, practice launch, nudge send,
export — with validated schemas and confirmations for important changes
(per vision: never silently alter commitments).

## Actual behavior

- `get_student_stats` (43 lines): `parameters={}`, 6 ints.
- `search_questions` (76 lines): substring scan + take.
- `schedule_lesson` (59 lines): unguarded parse.
- `create_plan`/`generate_lesson_blocks` (~56-59 lines): thin delegates.

## Code analysis

- `lib/features/mentor/services/tools/get_student_stats_tool.dart`
- `lib/features/mentor/services/tools/get_weak_topics_tool.dart`
- `lib/features/mentor/services/tools/schedule_lesson_tool.dart`
- `lib/features/mentor/services/tools/create_plan_tool.dart`
- `lib/features/mentor/services/tools/generate_lesson_blocks_tool.dart`
- `lib/features/mentor/services/tools/search_questions_tool.dart`

## Suggested approach

1. Add reschedule/cancel/pacing/nudge-send/export tools with JSON schemas + confirmation gates.
2. Robust date parsing (relative dates, locale, timezone) with validation errors.
3. Rich stats (trends, adherence, weak topics with evidence) instead of 6 ints.
4. Semantic search wiring (depends on embeddings issue).
