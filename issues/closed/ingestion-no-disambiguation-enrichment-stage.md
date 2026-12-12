# No disambiguation/enrichment stage — terse lecture notes pass through verbatim, failures yield generic fallback
Status: claimed by sk-vision-solidifier at 2026-10-17T23:58:00Z
## Vision ref

`agent_must_read.md` §9 (validate + improve AI content) + §11 ("if needed, more [content] to be generated and validated from online sources or the LLM itself") + `docs/vision_next_term.md` §4.3 (every auto-created artefact marked `ai-generated + validation status` until approved).

## Closeness: DRIFTING

Classify→summarize→generate→warnings works for clean material; ambiguous uni-lecture notes get no clarification, gap-filling, or enrichment. The failure path returns generic text blocks or null. `GeneratedBy.ai` exists but no validation-status field/marking/approval flow exists anywhere.

## Severity

Major — unclear sources produce unclear lessons with no signal.

## Affected area

- `lib/features/ingestion/services/content_pipeline.dart`
- `lib/features/lessons/services/lesson_agent_service.dart`
- `lib/core/data/enums.dart` / lesson models

## Description

- No enrich/disambiguate/clarify/knowledge-gap stage: grep in `lib/features/ingestion` + `lib/features/lessons` hits only question-validator plumbing and text fallbacks (`content_pipeline.dart` `_validateGeneratedQuestions`/`_isValidGeneratedQuestion`, `lesson_agent_service.dart:116-141` parse/fallback, `slide_deck_generator.dart` fallbacks). Classification failures return `''` (`_classifyTopic:740,748`, `_classifyChunk:187`); no confidence threshold, no `needsClarification/askUser`.
- `generateLessonFromSource:295-329` passes source text through; failure/empty/persist-fail returns null silently. `_fallbackBlocks:265-285` yields 2 generic l10n text blocks with no gap marking.
- §4.3 marking absent: `GeneratedBy{ai,manual,hybrid}` (`enums.dart:62-66`) set at `lesson_agent_service.dart:66,322`, persisted (`lesson_model.dart`, `lesson_adapter.dart`), but grep `validationStatus|validation_status` in `lib/` → zero hits. No pending/approved field, badge, or gate.

## Student impact

A terse 2-hour uni-lecture transcription with gaps and jargon becomes a summary + questions + lesson that inherit the ambiguity, marked `completed`, with no flag that the LLM had to guess. Student can't tell trusted content from filler.

## Steps to reproduce

1. Upload ambiguous lecture notes (fragments, undefined terms, missing steps).
2. Pipeline classifies (maybe wrong topic, substring match `744-748`), summarizes, generates — no clarification question, no gap list.
3. Lesson shows generic blocks if LLM failed; nothing marked `needs review`.

## Expected per vision vs Actual

- **Expected:** ambiguity detector → clarification prompts or gap-marked enrichment (LLM fills with flagged `needs-validation` spans), artefacts carry `ai-generated + validation status` until approved.
- **Actual:** verbatim passthrough; `''`/null/generic-block failures; warnings-only question check; no status field.

## Code analysis (file:line)

- `lib/features/ingestion/services/content_pipeline.dart:276-325,330-442,723-791`.
- `lib/features/lessons/services/lesson_agent_service.dart:114-141,265-329`.
- `lib/core/data/enums.dart:62-66`; `lib/features/lessons/data/models/lesson_model.dart:26,44,57,70`.
- `docs/vision_next_term.md:197-200`.

## Solidification criteria

Ambiguous sources produce either clarification questions or gap-flagged enriched lessons with `validationStatus` (pending/approved) visible in UI and readable via tool; test proves a gappy transcript yields flagged spans, never silent filler.
