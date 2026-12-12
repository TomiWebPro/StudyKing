# Self-reported wellbeing (fatigue level) not injected into mentor context

Status: claimed by builder at 2026-10-20T19:51:27Z
## Vision ref

`docs/vision_next_term.md` §3.1: "List context the LLM *needed* ... vs what
`AgentLoop` system prompt actually injects (gap → context-enrichment issue)."

`agent_must_read.md` §Mentor: "wellbeing support related to studying",
"motivation and encouragement", "accountability."

## Closeness assessment

DRIFTING — `MentorContextBuilder` (`mentor_context_builder.dart:369-371`) now injects
streak-at-risk context ("Your N-day streak is at risk — a short review will keep it
alive") and device status. However, **self-reported wellbeing** (fatigue level, stress,
motivation) is still NOT injected. The student can say "I'm exhausted" but the mentor
has no structured wellbeing context to reason about — it can only respond generically.

## Severity

Minor — wellbeing support is a nice-to-have enhancement, not a blocking gap.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart:369-371` — injects streak-
  at-risk and device status, but NOT self-reported wellbeing (fatigue/stress/motivation).
- `lib/features/mentor/services/mentor_service.dart` — no wellbeing input mechanism
  in mentor chat.
- `dry-run-test/scenario_overworked_student.md:45` — "Student self-reported wellbeing
  (fatigue level) | NO".

## Description

A student says "I'm exhausted, I've been studying until 2am." The mentor can see the
streak-at-risk context and schedule a rest day via `ScheduleRestDayTool`, but it has no
structured wellbeing context (fatigue level, stress indicators) to personalise its
response. The mentor gives generic encouragement rather than targeted wellbeing support.

## Steps to reproduce

1. Student has a 6-day study streak but hasn't studied today.
2. Student says: "I'm exhausted. I've been up until 2am every night this week."
3. Mentor sees streak-at-risk context but no fatigue level.
4. Mentor suggests a rest day but cannot personalise based on reported fatigue.

## Expected per vision vs Actual

- **Expected:** Mentor context includes a wellbeing-status line (e.g. "Student
  self-reported fatigue level: high; last studied 2am") so the LLM can give personalised
  wellbeing support.
- **Actual:** No wellbeing context is injected; mentor responds generically.

## Solidification criteria

Add a wellbeing-context field to `MentorContextBuilder` (e.g. injected from
`AgentMemoryStore` "wellbeing_fatigue_level" or a future wellbeing input widget).
Add a test verifying the context string contains wellbeing data. Update
`dry-run-test/scenario_overworked_student.md` context-audit table.
