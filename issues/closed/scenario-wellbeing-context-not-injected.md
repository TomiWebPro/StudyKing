# Mentor context does not inject streak-risk or wellbeing status, so the LLM cannot proactively warn at-risk streaks

Status: claimed by sk-e2e-validator at 2026-10-17T07:51:05Z
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed … vs what `AgentLoop` system prompt actually injects."

Dry-run-test scenario `scenario_overworked_student.md` Step 2 (PARTIAL):
> "Streak tracking exists in dashboard. No dedicated streak-preservation nudge in
> `EngagementNudgeModel`."

`agent_must_read.md`: "The platform should proactively engage students with …
accountability messaging."

## Closeness: DRIFTING

`MentorContextBuilder.buildContextPrompt()` injects **streak count** only when
`consecutiveDays >= 7` (positive reinforcement) or `>= 3` (mild encouragement), but
**never injects streak-at-risk warnings**. There is no context field telling the LLM
"the student's streak is about to break" or "the student hasn't studied today and has a
7-day streak." The `MentorWellbeingService` checks inactivity (≥48h, ≥7d, ≥14d, ≥30d) but
does not inject streak-risk into the **agent system prompt** — nudges are generated
proactively but the LLM cannot factor streak risk into conversational responses.

## Severity

Minor — reduces the quality of proactive wellbeing guidance; streak-preservation nudges are
absent from the agent's conversational context.

## Affected area

`lib/features/mentor/services/mentor_context_builder.dart` — `buildContextPrompt()`
(lines 176–180).

## Student impact

A student with a 6-day streak who hasn't studied today receives no contextual warning in
the mentor conversation. The mentor cannot say "Your 6-day streak is at risk — study
today to keep it going."

## Steps to reproduce

1. Student has studied for 6 consecutive days, missing today.
2. Opens mentor chat and asks "What should I do today?"
3. Observe: the mentor context includes no streak-at-risk signal — only generic progress.

## Expected per vision vs Actual

- **Expected:** System prompt includes streak-risk status (e.g., "Student has a 6-day
  streak and hasn't studied today — streak at risk of breaking").
- **Actual:** `mentor_context_builder.dart:176-180` only injects streak milestones
  (>= 7 days → `mentorContextStreak`, >= 3 days → `mentorContextStreakGood`). No
  at-risk injection exists. Streak data lives in the dashboard but is not surfaced to
  the mentor agent when the streak is vulnerable.

## Code analysis

- `lib/features/mentor/services/mentor_context_builder.dart:176-180` — streak injection
  only for milestone counts, not risk.
- `lib/features/mentor/services/mentor_wellbeing_service.dart:132-176` — `_checkStreak`
  only fires for inactivity (> 48h), not for "streak about to break" (< 24h).
- `lib/features/dashboard/` — streak tracking exists but is isolated from mentor context.

## Solidification criteria

A student with a streak at risk of breaking receives a mentor message like: "Your 6-day
streak is at risk — you haven't studied today. A 20-minute review will keep it alive."
This requires injecting streak-risk into the agent system prompt.
