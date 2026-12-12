# PDF figures/charts silently dropped — dead [img:] placeholders never rendered, no reconstruction tool
Status: claimed by sk-vision-solidifier at 2026-10-20T01:42:59Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §24 (rich rendering for mathematical and scientific content, including graphs and charts) + §16-23 (vision-based interpretation of student work; screenshots; visual content integrated into the learning system).

## Closeness: MISSING

Text extraction is solid (PDF regex, DOCX/EPUB/XLSX/PPTX/ODT, web main-content); visual content is not. PDF images are ignored at parse time; office formats emit string placeholders with zero consumers; no UI renders them and no agent tool reconstructs charts for lessons.

## Severity

Major — STEM textbook figures/charts lost; LLM works from text with holes.

## Affected area

- `lib/core/data/extraction/pdf_extractor.dart`
- `lib/features/ingestion/services/document_extractor.dart`
- `lib/core/widgets/rich_content_renderer.dart`
- `lib/core/services/vision_interpretation_service.dart`
- `lib/core/providers/llm_agent_providers.dart` (tools)

## Description

- PDF extractor parses `Tj`/`TJ` only (`pdf_extractor.dart:230-296`, regex `:272-274`); `/Resources`/`/XObject`/`/Image`/`Do` ignored; grep image/chart in file hits only OCR-not-available notes (`:47,90`). Scanned PDFs fail `no_text_found` (`:90`).
- DOCX/PPTX/ODT resolve only relationship strings: `[img:$imagePath]` written into text (`document_extractor.dart:680,994,1102`; resolvers `:726-747,1011-1032`); archive bytes never read, no base64/file copy. Grep `\[img:` in `lib/` → exactly those 3 producer lines, zero consumers. `Embedded Images` footers (`:641,1002,1055`) are text-only.
- Nothing renders them: no `Image.memory/file/network` for source images in `lib/`; `rich_content_renderer.dart:102-155` handles `$$`/`$` math only; `graph_drawing_widget.dart` is student-input canvas, not source-chart rendering; `vision_interpretation_service.dart:8-14,23-44` is OCR-text-only by docstring.
- No LLM chart tool: 16 registered tools (`llm_agent_providers.dart:64-135`) include ingest/variants/pre-generate but no `RenderChart/Plot/Mermaid/Diagram`; only prompt hint `prompts.dart:99` ("use more diagrams") with no tool behind it. Dead `ExtractImages`/`ReconstructChart` concepts don't exist.

## Student impact

Charts, graphs, diagrams in PDFs vanish; office-doc images become literal `[img:word/media/image1.png]` strings inside `extractedText` that flow into LLM prompts and summaries. Lessons generated from such sources describe figures that were never seen; students never get reconstructed visuals.

## Steps to reproduce

1. Upload a PDF chapter with 5 figures/charts (text + `/XObject` images).
2. Observe extracted text with no figure slots; `[img:]` absent (PDF path) or dead strings (DOCX path).
3. Generate lesson → text-only, no chart data; check UI → no figure rendering; check agent tools → no chart reconstruction tool.

## Expected per vision vs Actual

- **Expected:** figures extracted (bytes/refs + page + caption), stored per source, rendered in revisit UX, vision-interpreted, and LLM-equipped with a chart/graph reconstruction tool emitting renderable specs for lessons.
- **Actual:** figures dropped (PDF) or dead strings (office); OCR-text-only vision; math-only renderer; no tool.

## Code analysis (file:line)

- `lib/core/data/extraction/pdf_extractor.dart:38-49,87-91,230-296`.
- `lib/features/ingestion/services/document_extractor.dart:608-648,650-687,726-747,975-1032,1044-1107`; `_extractImage:225-264`.
- `lib/core/widgets/rich_content_renderer.dart:1-169`.
- `lib/core/services/vision_interpretation_service.dart:8-44`.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:53` (text-only input).

## Solidification criteria

Figures survive ingestion (stored refs + page + caption), render in source revisit UX, feed vision interpretation, and an agent tool reconstructs charts/graphs into renderable lesson blocks; test proves a charted PDF yields viewable figures + a reconstructed lesson visual, with zero raw `[img:]` strings leaking to prompts.
