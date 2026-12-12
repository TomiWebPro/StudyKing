# Ingestion classifies source chunks into topics but the confidence score is computed and discarded — mentor LLM cannot assess reliability of topic-link assignments

Status: claimed by builder at 2026-10-20T19:06:33Z
## Vision ref

`agent_must_read.md` §9 (correctness mandate):
> "AI-generated content should not be blindly trusted; correctness, consistency,
> and usefulness should be continuously validated and improved."

`agent_must_read.md` §11 (content ingestion):
> "The system should intelligently process, organize, classify, validate, and
> integrate this material into the broader learning system."

`docs/vision_next_term.md` §4.3:
> "every auto-created artefact is marked `ai-generated + validation status` until
> human/validator approves (see `agent_must_read.md` correctness mandate)."

`docs/vision_next_term.md` §3.1 (scenario audit):
> "List context the LLM needed (mastery weak topics? adherence? lesson history?
> uploaded PDFs?) vs what `AgentLoop` system prompt actually injects (gap →
> context-enrichment issue)."

Dry-run-test scenario `scenario_ingestion_pdf_to_knowledge_base.md:43`:
> "Source-topic link confidence | NO | Ingestion does not score confidence of
> topic assignment; the mentor sees titles only."

## Closeness assessment

DRIFTING — The ingestion pipeline DOES compute a classification confidence
score for chunk→topic assignment (`ClassificationResult.confidence` in
`chunked_content_processor.dart`), and the mentor context builder DOES now
proactively inject source excerpts (chunk text + page numbers) via
`_loadSourceExcerpts()` (`mentor_context_builder.dart`). However, the
classification confidence score itself is only logged at debug level
(`content_pipeline.dart:332`) and is NEVER persisted on the `Source` model
(`source_model.dart` has no `confidence` field) and NEVER injected into the
mentor context prompt. The mentor LLM cannot therefore assess whether a cited
source chunk was classified as belonging to a topic with high confidence
(e.g. 90%) or barely above chance (e.g. 40%), contradicting the correctness
mandate to "not blindly trust" AI-generated classifications.

## Severity

Minor — a low-confidence chunk citation is usually still useful to the student,
and the mentor can read the excerpt text to judge relevance. However, the lack
of a confidence signal means the mentor cannot warn the student about
potentially misclassified content, and there is no transparency into
classification quality per `vision_next_term.md` §4.3.

## Affected area

- `lib/features/ingestion/services/chunked_content_processor.dart:224-235` —
  `classifyChunks()` computes `ClassificationResult.confidence` (vote share)
  but the result is consumed only by `content_pipeline.dart` for logging.
- `lib/features/ingestion/services/content_pipeline.dart:327-332` — the
  confidence value is logged at debug level (`_logger.d(...)`) and then
  discarded; `matchedTopicId` is persisted on the `Source` but `confidence`
  is not.
- `lib/core/data/models/source_model.dart` — `Source` has `topicId`
  (HiveField 5) but no `topicConfidence` field.
- `lib/features/mentor/services/mentor_context_builder.dart:698-737` —
  `_appendSourceInventory()` injects source titles per syllabus but no
  confidence or validation status.
- `lib/features/mentor/services/mentor_context_builder.dart:739-810` —
  `_loadSourceExcerpts()` / `_appendSourceExcerpts()` inject chunk text and
  page numbers but not the classification confidence.

## Description

During ingestion, `_ChunkedContentProcessor.classifyChunks()` tallies LLM
votes per topic and produces a `ClassificationResult` with a `confidence`
field (the winning topic's vote share, 0.0–1.0). This value is logged at
debug level in `content_pipeline.dart:332` but never stored on the `Source`
or `SourceChunk` model. When `MentorContextBuilder` later builds the mentor
prompt, it injects source titles and excerpt text but no confidence signal.
The mentor LLM therefore treats every topic-assignment as equally reliable.

## Student impact

A student uploads a textbook. The system classifies chunks into topics
(e.g. "aldol condensation" → "Organic Chemistry > Reactions"). Some
classifications are high-confidence (90% of votes), others are near-chance
(40%). The mentor cites a low-confidence chunk as if it were authoritative:
"This passage from your textbook covers Reactions." If the classification
was wrong, the mentor has no signal to hedge — it cannot say "I'm only 40%
confident this is about Reactions, so verify with your textbook."

## Steps to reproduce

1. Student uploads a PDF textbook with chunks covering multiple topics.
2. The ingestion pipeline classifies chunks via `classifyChunks()`; each
   `ClassificationResult` carries a `confidence` score.
3. The confidence is logged at debug level (`content_pipeline.dart:332`)
   but never persisted.
4. Student opens mentor chat and asks: "What did my textbook say about
   aldol condensation?"
5. The mentor context includes source excerpts (via `_loadSourceExcerpts`)
   but no confidence signal — the mentor treats all excerpt-topic links as
   equally reliable.

## Expected per vision vs Actual

- **Expected:** Classification confidence is persisted on the `Source` model
  (e.g. `topicConfidence` field alongside `topicId`) and injected into the
  mentor context prompt alongside the topic assignment (e.g.
  "Source 'Organic Chemistry (textbook)' — chunk classified as
  'Reactions' with 85% confidence"). This lets the mentor hedge or verify
  low-confidence citations, satisfying the correctness mandate.
- **Actual:** `content_pipeline.dart:332` logs the confidence at debug level
  only; `source_model.dart` has no confidence field; `MentorContextBuilder`
  injects topics and excerpts but never confidence.

## Code analysis (file:line)

- `lib/features/ingestion/services/chunked_content_processor.dart:224-235` —
  `confidence = sortedVotes.first.value / votes.values.reduce(...)` →
  `ClassificationResult(topicId, confidence)`.
- `lib/features/ingestion/services/chunked_content_processor.dart:510-516` —
  `ClassificationResult` class with `confidence` field.
- `lib/features/ingestion/services/content_pipeline.dart:327-344` —
  `matchedTopicId` persisted via `updated.copyWith(topicId: matchedTopicId)`
  and `_saveSource(updated)`; `classificationResult.confidence` never persisted.
- `lib/core/data/models/source_model.dart:25` — `final String topicId`
  (HiveField 5); no `topicConfidence` field exists.
- `lib/features/mentor/services/mentor_context_builder.dart:739-810` —
  `_loadSourceExcerpts()` / `_appendSourceExcerpts()` inject excerpt text,
  source title, page range, and heading; no confidence.
- `lib/features/mentor/services/mentor_context_builder.dart:679-737` —
  `_getSourceInventory()` / `_appendSourceInventory()` inject source titles
  per syllabus; no confidence.

## Solidification criteria

1. Add a `topicConfidence` field to the `Source` model and persist it during
   ingestion (`content_pipeline.dart`).
2. Include `topicConfidence` in the `SourceChunkSearchMatch` and `searchChunks`
   result so the mentor context builder can surface it.
3. Inject a bounded confidence summary into `MentorContextBuilder` alongside
   topic assignments (e.g. "3 sources classified, avg confidence 85%").
4. A unit test verifies `Source.copyWith(topicConfidence:)` round-trips the
   value through Hive serialization.
5. A test verifies the mentor context prompt string contains a confidence
   signal when classification confidence is available.
