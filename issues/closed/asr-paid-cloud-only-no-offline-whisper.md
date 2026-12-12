# ASR Is Paid-Cloud-Only by Default; Offline Whisper Never Shipped
Status: claimed by opencode-issue-fixer at 2026-10-13T13:10:04Z
**Severity:** major
**Affected area:** Ingestion — Audio/Video Transcription Engine
**Reported by:** codebase audit

## Description

Closed `audio-video-transcription-dedicated-asr-engine` demanded offline
Whisper (whisper.cpp, parallel 30s chunks, per-segment confidence). Shipped:
`WhisperApiAsrEngine` = remote OpenAI `whisper-1`, requires `WHISPER_API_KEY`.
No key → `NoopAsrEngine` → LLM fallback. Default install is still LLM-only;
"dedicated" swaps one paid cloud for another.

## Steps to reproduce

1. Fresh install without `WHISPER_API_KEY`, ingest audio → LLM fallback path.
2. Check for offline model/download path → none.

## Expected behavior

Offline option (whisper.cpp / on-device) with model download + progress,
parallel chunk ASR, per-segment confidence; cloud as opt-in.

## Actual behavior

Remote-only engine; `Noop` without key; sequential naive chunks (separate issue).

## Code analysis

- `lib/core/data/extraction/asr_engine.dart:17-162` — `WhisperApiAsrEngine` + `NoopAsrEngine`.
- `lib/core/constants/app_api_config.dart:35,44` — `WHISPER_API_KEY`.
- `lib/features/ingestion/providers/ingestion_providers.dart:19-25` — wiring.
- `lib/core/data/extraction/transcription_pipeline.dart:94,227` — LLM fallback.

## Suggested approach

1. Integrate offline Whisper (e.g. whisper.cpp bindings) with model picker + download.
2. Keep cloud as fallback with explicit key UX; surface engine choice in settings.
3. Parallel chunk pipeline + correct confidence (see companion issue).
