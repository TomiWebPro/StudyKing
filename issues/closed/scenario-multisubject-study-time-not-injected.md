# Mentor context does not inject per-subject study time / daily cap adherence

Status: claimed by omnicoder at 2026-10-24T10:10:52Z (took over from vision-solidifier, stale)
## Vision ref

`docs/vision_next_term.md` §3.1: "List context the LLM *needed* ... vs what
`AgentLoop` system prompt actually injects (gap → context-enrichment issue)."

`docs/vision_next_term.md` §3.1 (scenario audit): "comprehension rubric: reading level,
actionability (exactly one clear next action?), confirmation discipline."

## Closeness assessment

DRIFTING — `mentor_context_builder.dart:202-208` injects today's aggregate study time
but NOT a per-subject breakdown. `StudyProgressTracker` tracks per-subject mastery but
the mentor context prompt only shows aggregate stats. A student juggling multiple
syllabi (Physics, Chemistry, Math) cannot ask "How much time did I spend on each
subject today?" and get an answer from the mentor LLM.

## Severity

Minor — usability friction for multi-subject students; no crash or data loss.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart:202-208` — injects today's
  study time but not per-subject breakdown.
- `lib/core/services/study_progress_tracker.dart` — has per-subject data but does not
  surface it to mentor context.
- `dry-run-test/scenario_multisubject_juggling.md:49-50` — "Per-subject study time /
  streak | PARTIAL", "Daily study cap adherence per subject | NO".

## Description

A multi-syllabus student says "I want to focus 60% of my time on Physics today."
The mentor cannot see the current per-subject breakdown or daily cap adherence, so
it cannot verify or enforce the requested distribution.

## Steps to reproduce

1. Student has subjects: Physics, Chemistry, Math with varying daily study time.
2. Student opens mentor chat: "How much time did I spend on each subject today?"
3. Mentor can only see aggregate time, not per-subject breakdown.
4. Mentor cannot verify cap adherence per subject.

## Expected per vision vs Actual

- **Expected:** Mentor context includes per-subject study time (e.g.
  "Today: Physics 45min/90min, Chemistry 30min/60min, Math 20min/45min") and
  per-subject cap adherence status.
- **Actual:** Only aggregate study time is injected.

## Solidification criteria

Extend `MentorContextBuilder` to inject a per-subject study-time summary and cap-
adherence status. Add a test verifying the context string contains per-subject data.
Update `dry-run-test/scenario_multisubject_juggling.md` context-audit table.
