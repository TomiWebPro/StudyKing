# OCR Partial: LLM Fallback Still Hardcoded 0.7, Desktop Has No Engine

**Severity:** major
**Affected area:** Ingestion — OCR Pipeline
**Reported by:** codebase audit

## Description

Closed `proper-ocr-engine-integration` shipped pluggable engines + modes,
but: `LlmOcrEngine` still returns hardcoded `0.7` (the exact value the issue
complained about, moved); `MlKitOcrEngine` is Android/iOS-only, so
desktop/web/Linux tests are LLM-only; no Tesseract fallback as suggested.

## Steps to reproduce

1. Run OCR on desktop → `ml_kit_unavailable`, LLM path with `0.7` confidence.
2. Observe confidence-gated routing (`lowConfidenceThreshold=0.6`) always passes LLM output.

## Expected behavior

Real confidence on all paths (Tesseract/desktop engine, ML Kit mobile,
LLM with `supportsConfidence=false` clearly flagged); no hardcoded 0.7
masquerading as measured confidence.

## Actual behavior

- `LlmOcrEngine`: `fallbackConfidence=0.7`, `supportsConfidence=false`, emits `OcrSegment(text,0.7)`.
- `MlKitOcrEngine`: non-Android/iOS → failure.
- `OcrMode.fast/accurate/hybrid` default hybrid, but hybrid on desktop = LLM.

## Code analysis

- `lib/core/data/extraction/ocr_engine.dart:99-106`, `ml_kit_ocr_engine.dart:15-36`.
- `lib/core/data/extraction/llm_ocr_engine.dart:21,27,85-86`.
- `lib/core/data/extraction/ocr_extractor.dart:42,48,109-114`, `ocr_provider.dart:8`.
- `pubspec.yaml:34` — only `google_mlkit_text_recognition`.

## Suggested approach

1. Add desktop OCR fallback (Tesseract bindings or cloud vision opt-in).
2. LLM path: mark confidence unknown (`null`/`NaN` + `supportsConfidence=false`) instead of 0.7; fix threshold routing.
3. Settings UI already has `ocrModeProvider` — surface per-engine status.
