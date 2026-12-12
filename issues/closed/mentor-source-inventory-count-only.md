# Mentor prompt sees source count only — monthly PDFs invisible to the LLM unless a tool happens to run
Status: claimed by sk-mentor-solidifier at 2026-10-16T19:01:16Z
## Vision ref

`agent_must_read.md` §11 (integrate uploaded material into the broader learning system) + `docs/vision_next_term.md` §3.1 (context the LLM needed vs what the system prompt actually injects).

## Closeness: DRIFTING

Mentor context is otherwise rich (stats, weak-top-5, adherence, roadmaps, LTM); uploaded-material inventory is the hole. The builder queries the source repo and discards everything except `.length`, so content added monthly never appears in the prompt. The LLM must guess or lucky-tool-call its way to content awareness.

## Severity

Major — LLM blind to evolving content.

## Affected area

- Mentor context builder source inventory

## Description

`mentor_context_builder.dart:389-397` `_getSourceCount()` calls `SourceRepository.getByStudent` and returns only `int` (or -1); the LLM prompt gets a "no materials" sentinel vs silence — never titles/counts per syllabus. Monthly PDFs appear nowhere in the system prompt. Discovery depends on the agent voluntarily calling `get_syllabus_structure` / `search_questions` / `get_lesson_history(includeContent:true)`, which the empty-user gate and null-agent paths already suppress.

## Student impact

Student uploads new PDFs each month; mentor replies ignore them ("you have no materials" vs silence) unless the student explicitly points at them. Progress understanding drifts from reality as content grows.

## Steps to reproduce

1. Student has a plan + 3 PDFs uploaded in January.
2. Uploads 5 more PDFs in February across two syllabi.
3. Asks mentor "what should I study from my new materials?" — system prompt contains no titles/counts; answer is generic unless a tool call happens to enumerate them.

## Expected per vision vs Actual

- **Expected:** per-syllabus source inventory (titles/counts, recency) in context, refreshed live as content grows.
- **Actual:** count-only sentinel; titles discarded.

## Code analysis (file:line)

- `lib/features/mentor/services/mentor_context_builder.dart:88,99-101,389-397` source count sentinel.
- `lib/features/mentor/services/mentor_context_builder.dart:66-253` full prompt — no source enumeration among the take(N)-capped sections (`:132,157,170,176-178,186`).

## Solidification criteria

After monthly uploads, the next mentor turn's system prompt includes per-syllabus source titles/counts (capped, e.g. top-N + "+M more"); service test asserts inventory appears and updates when new sources are added.
