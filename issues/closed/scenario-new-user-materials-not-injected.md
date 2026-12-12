# New-user first-launch: mentor does not inject uploaded materials / syllabus state

Status: claimed by agent@opencode:pid2425729 at 2026-10-26T11:12:11Z (took over from vision-solidifier, stale)
## Vision ref

`docs/vision_next_term.md` §3.1: "List context the LLM *needed* (mastery weak topics?
adherence? lesson history? uploaded PDFs?) vs what `AgentLoop` system prompt actually
injects (gap → context-enrichment issue)."

`agent_must_read.md` §Mentor: "helping decide what to study next", "creating new courses
or subject plans."

## Closeness assessment

DRIFTING — `AgentMemoryStore` (`agent_memory.dart`) exists as a key-value store for
student facts, but it is NOT populated on first launch. `MentorContextBuilder` does not
query the ingestion repository (`SourceRepository`) to determine whether the student has
uploaded any materials. Consequently, a first-run mentor cannot tell the student "I don't
have your IB Chemistry syllabus yet — would you like to upload it or shall I use the
standard curriculum?" The onboarding flow exists (`lib/features/onboarding/`) but does
not mention AI mentor guidance or prompt for syllabus upload as a first action.

## Severity

Major — a new student opening the app for the first time gets no guidance to upload
their syllabus, so the mentor cannot personalise the learning plan.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart` — does not query
  `SourceRepository` or `AgentMemoryStore` for ingestion state on first launch.
- `lib/features/mentor/services/mentor_service.dart:146` — `hasMeaningfulData()` returns
  a generic "no subjects" message, not a syllabus-guided prompt.
- `lib/features/onboarding/` — onboarding exists but does not prompt for syllabus upload
  or mention AI mentor.
- `dry-run-test/scenario_new_user_learn_chemistry.md:44-50` — "Uploaded materials list
  (syllabus, textbooks, notes) | NO".

## Description

A new user opens StudyKing for the first time and says "I want to learn IB Chemistry in
90 days." The mentor calls `CreatePlanTool` (when API key is set) but has no context
that the student has no uploaded syllabus. It generates a generic plan instead of asking
"Would you like to upload your syllabus so I can tailor the plan?"

## Steps to reproduce

1. Fresh install — no subjects, no uploaded materials.
2. Student types: "I want to learn IB Chemistry in 90 days."
3. Mentor does not mention uploading a syllabus.
4. A generic plan is generated without syllabus-guided topic decomposition.

## Expected per vision vs Actual

- **Expected:** Mentor context includes ingestion state; first-run mentor asks the
  student to upload their syllabus before generating a plan.
- **Actual:** Mentor has no ingestion state in context; produces a generic plan.

## Solidification criteria

Inject uploaded-materials count and syllabus presence into `MentorContextBuilder`. Add a
first-run nudge in `MentorService.hasMeaningfulData()` when no subjects exist. Update
`dry-run-test/scenario_new_user_learn_chemistry.md` context-audit table.
