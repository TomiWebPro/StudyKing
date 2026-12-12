# Vision Interpretation Is OCR-Text-Only, No Diagram Reasoning
Status: claimed by opencode-agent at 2026-10-13T14:07:23Z
**Severity:** critical
**Affected area:** Teaching, Practice — Image/Student-Work Interpretation
**Reported by:** codebase audit

## Description

Vision promise ("vision-based interpretation of student work, graphs/charts")
is a thin OCR wrapper: base64 → `OcrExtractor.extractText` → `trim()`. No
diagram, graph, geometry, or math-layout reasoning; handwriting + vision
collapses to OCR text.

## Steps to reproduce

1. Upload a photo of a graph, geometry diagram, or multi-step working.
2. Observe output is flat OCR text or `failure('No text recognized')`; structure lost.

## Expected behavior

Vision-capable path: diagram/graph/chart understanding, bounding regions,
math layout, confidence routing to multimodal LLM; OCR as one signal, not
the whole pipeline.

## Actual behavior

`interpretImage` returns OCR text only; empty text → failure.

## Code analysis

- `lib/core/services/vision_interpretation_service.dart:19-40` — full logic.
- Doc comment claims "vision-capable OcrExtractor" but extractor returns text.

## Suggested approach

1. Add multimodal image path (provider vision API) alongside OCR.
2. Fuse OCR segments + vision description + confidence; return structured result.
3. Route diagrams/graphs to vision, plain text to OCR/fast path.
4. Tests with graph/diagram/handwriting fixtures.
