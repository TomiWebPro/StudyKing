# Textbook chapters flattened — Markdown-only section split, no chapter model, per-page data discarded
Status: claimed by vision-solidifier at 2026-10-18T04:29:10Z
## Vision ref

`agent_must_read.md` §11:
> "The system should intelligently process, organize, classify, validate, and integrate this material into the broader learning system."

`agent_must_read.md` §13 (questions linked to sources/topics/syllabi; content blocks organized for lessons).

## Closeness: DRIFTING

Paragraph/char chunking works for flat notes; textbook structure (chapters, sections, exercises, page order) is lost. The chunk model has hierarchy slots that stay null, section detection is Markdown-only, true PDF pagination is discarded, and `Source` stores one flat JSON string with a single `topicId`.

## Severity

Major — chapter-organized study + source-linked lessons/questions impossible at book scale.

## Affected area

- `lib/features/ingestion/services/chunked_content_processor.dart`
- `lib/features/ingestion/services/document_extractor.dart`
- `lib/core/data/extraction/pdf_extractor.dart`
- `lib/core/data/models/source_model.dart`
- `lib/features/ingestion/services/extraction_result.dart`

## Description

- `SourceChunk` (`source_chunk.dart:1-31`) has `heading/pageStart/pageEnd`, but `_chunkContent` (`document_extractor.dart:335-351`) emits one chunk per paragraph with pages null; single-blob dense page (`paragraphs<=1`) yields zero chunks (`:337-338`); fallback (`:185-204`) emits one chunk with `pageEnd=paragraph-count` mislabeled as pages.
- Section split is Markdown ATX+Setext only (`chunked_content_processor.dart:99-106`); no `Chapter N|Unit|Lesson|1.2|Exercise` detection. Heading heuristics are `#`-prefix or ALL-CAPS<100 (`:108-120`, `document_extractor.dart:25-29,353-371`).
- PDF per-page data discarded: `pdf_extractor.dart:24,32,97,111-114` tracks pages, but `document_extractor.dart:150-166` keeps only `text+pageCount`.
- `Source` (`source_model.dart:52-55`) stores flat `chunks` JSON string + `extractionMeta`; no chapters/headings/pages fields; single `topicId`. Downstream uses only `chunk.text+chunkIndex` (classify/summarize/questions; tag `chunk_${index}` at `content_pipeline.dart:692`) — heading/pages never drive grouping or navigation.

## Student impact

A textbook ingests as undifferentiated paragraphs/chars, not chapters. Student cannot revisit "Chapter 4", LLM cannot plan lessons per chapter or scope question variants per section, and generated questions all link to one topicId instead of their chapter block.

## Steps to reproduce

1. Upload a 12-chapter textbook PDF (numbered "Chapter N" headings, no Markdown).
2. Observe chunks split at 3000 chars mid-chapter, headings null, pages null, one flat `chunks` string, single topicId.
3. Try to plan "lessons for Chapter 4" or practice "Chapter 4 questions" — no chapter entity exists.

## Expected per vision vs Actual

- **Expected:** chapter/section entities (title, page range, chunk refs), chapter-aware chunking, per-block topic links, LLM tools reading by chapter.
- **Actual:** flat chunks string; Markdown-only split; pages dropped; single topicId per source.

## Code analysis (file:line)

- `lib/features/ingestion/data/models/source_chunk.dart:1-31`.
- `lib/features/ingestion/services/chunked_content_processor.dart:25-120`.
- `lib/features/ingestion/services/document_extractor.dart:25-29,150-210,335-371`.
- `lib/core/data/extraction/pdf_extractor.dart:24,32,97,111-114`.
- `lib/core/data/models/source_model.dart:5-6,52-55`.
- `lib/features/ingestion/services/extraction_result.dart:3-44`; `lib/features/ingestion/services/content_pipeline.dart:253-271,692`.

## Solidification criteria

Textbook ingests into chapter/section entities with page ranges; questions/lessons link per block; LLM can list chapters and read one chapter's chunks via tool; tests assert chapter detection on numbered headings + per-block question linkage.
