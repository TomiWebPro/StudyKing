# Ingested content not revisitable as organized material — no paged/chunk/transcript view, chunks JSON never displayed
Status: claimed by vision-solidifier at 2026-10-17T15:04:20Z
## Vision ref

`agent_must_read.md` §5-9 (cohesive system; structured knowledge of content/lessons/questions/attempts; content clear to revisit) — after ingestion, the student should re-open the material as pages/chapters/transcript, not as a summary + question list.

## Closeness: DRIFTING

Source detail shows status/summary/questions/practice CTA correctly; the source material itself (pages, chunks with headings, timestamped transcript, chapter navigation, search) is absent. The stored `chunks` JSON is write-only from the UI's perspective.

## Severity

Major — "clear to revisit" fails; ingestion output is a dead end for study.

## Affected area

- `lib/features/ingestion/presentation/source_detail_screen.dart`
- `lib/core/data/models/source_model.dart` (chunks as opaque string)

## Description

- `source_detail_screen.dart` grep chunk|transcript|page|heading|timestamp → zero content-view hits; matched lines are only question-model wiring (`:4-56`), question list (`:117-129,492-518`), practice CTA (`:525-542,627-638`), summary section (`:438-445`), reprocess (`:155-267`), topic warning (`:547-565`). No chunks parsing, no page navigation, no transcript-with-timestamps view, no chapter list, no in-source search (search controller exists for questions only).
- `Source.chunks` is an opaque JSON string (`source_model.dart:52-55`); `extractionMeta` likewise. Timestamps exist in ASR segments (`transcription_pipeline.dart:151-163`) but are flattened into `extractedText` text; durations/confidences kept, segment list dropped.
- Questions link back only via `sourceIds`; no "jump to source page" affordance.

## Student impact

After uploading a book chapter or 2h transcript, the student cannot page through it, jump to Chapter 4, read timestamped segments, or search within the source. The material exists in Hive but is unreachable as study content — only its derivatives (summary/questions) are visible.

## Steps to reproduce

1. Ingest a multi-chapter PDF or transcribed lecture.
2. Open Source Detail → summary + questions + practice button present; no paged/chunk/transcript/chapter view.
3. Try to re-read page 10 or jump to 01:23:00 in the transcript — impossible.

## Expected per vision vs Actual

- **Expected:** paged/chapter view, chunk list with headings, timestamped transcript with seek, in-source search, question→source-page jump.
- **Actual:** summary + flat question list + practice CTA; chunks JSON write-only.

## Code analysis (file:line)

- `lib/features/ingestion/presentation/source_detail_screen.dart:1-120,438-445,492-565,627-638`.
- `lib/core/data/models/source_model.dart:42-55`.
- `lib/features/ingestion/services/extraction_result.dart:3-44` (segments flattened at write time).

## Solidification criteria

Source detail renders paged/chunk/chapter navigation + timestamped transcript + in-source search + question→page jump; widget test proves a multi-chunk source pages correctly and a transcript seeks by timestamp.
