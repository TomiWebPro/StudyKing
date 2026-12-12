# Mentor context does not inject uploaded-materials / missing-syllabus state, so the agent never nudges a new student to upload content

Status: claimed by sk-builder at 2026-10-15T22:30:44Z
## Vision ref

`docs/vision_next_term.md` §3 (Scenario simulations):
> "List context the LLM needed … vs what `AgentLoop` system prompt actually injects (gap → context-enrichment issue)."

Dry-run-test scenario `scenario_new_user_learn_chemistry.md` Step 2 (FAIL):
> "A first-run coach should ask: 'Upload your syllabus, textbook, or notes to get personalised lessons.'"

## Closeness: DRIFTING

The mentor context builder (`MentorContextBuilder.buildContextPrompt`) injects progress
stats, weak topics, plan/roadmap, upcoming/missed lessons, streak, session activity, and
learning-method insights — but **never queries ingestion state** (uploaded sources,
syllabi, textbooks, processing status). The `GetSyllabusStructureTool` exists but is only
invoked on-demand when the LLM asks for it; nothing in the system prompt proactively
informs the LLM that materials are missing. As a result the mentor cannot proactively
nudge a new student to upload content.

## Severity

Major — a brand-new student opening the app with zero materials receives no guidance to
upload their syllabus, defeating the "preparation during off-periods" thesis.

## Affected area

`lib/features/mentor/services/mentor_context_builder.dart` — `buildContextPrompt()`
(lines 52–220). No ingestion-state query exists.

## Student impact

New user says "I want to learn IB Chemistry in 90 days" but has not uploaded any
materials. The mentor cannot ask "I don't have your IB Chemistry syllabus yet — would you
like to upload it?" because the system prompt never tells the LLM that materials are
absent.

## Steps to reproduce

1. Fresh install, no API key configured yet (or Ollama set up).
2. Student types in mentor chat: "I want to learn IB Chemistry in 90 days."
3. Observe: mentor responds about creating a plan but never asks about uploaded materials.

## Expected per vision vs Actual

- **Expected:** System prompt includes a "missing materials" directive when no sources are
  uploaded, so the LLM asks the student to upload a syllabus or uses a standard curriculum.
- **Actual:** `MentorContextBuilder.buildContextPrompt()` (line 52–220) loads progress,
  mastery, plan, sessions, and learning analytics, but **does not query**
  `SourceRepository` or ingestion state at any point.

## Code analysis

- `lib/features/mentor/services/mentor_context_builder.dart:52-220` — `buildContextPrompt()`
  builds context from stats, weak topics, plan, roadmaps, pending actions, lessons,
  sessions, streak, and learning analytics. No ingestion query.
- `lib/features/mentor/services/mentor_context_builder.dart:45` — `currentSyllabusContext`
  only reflects active syllabus goals from the plan, not uploaded-but-unlinked materials.
- `lib/features/mentor/services/tools/get_syllabus_structure_tool.dart:6` — tool exists
  but is reactive (only called when LLM asks), not proactive.

## Suggested approach

Add an ingestion-state audit to `MentorContextBuilder.buildContextPrompt()`:
query `SourceRepository` for the count of uploaded sources; if zero, inject a directive:
"You have no uploaded study materials. When the student asks about a course, suggest
uploading a syllabus or using a standard curriculum." Add a `prep` or `context` service
test per `AGENTS.md` placement.
