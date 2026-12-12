# Audio Chunking Splits Mid-Frame; YouTube Fallback Asks LLM to Hallucinate

**Severity:** critical
**Affected area:** Ingestion — Audio/Video Transcription
**Reported by:** codebase audit

## Description

Two load-bearing bugs: (1) chunked transcription splits compressed bytes by
`sublist`, producing invalid `chunk_*.mp3` frames for Whisper; (2) YouTube
transcript miss falls back to prompting the LLM with video ID/URL —
hallucinated transcript ingested as source truth.

## Steps to reproduce

1. Ingest a >25MB audio file → corrupt chunks sent to ASR.
2. Ingest a YouTube URL without captions → LLM invents transcript from ID/URL.

## Expected behavior

Frame-aware audio segmentation (ffmpeg/decoder boundaries), sequential→parallel
chunk ASR with per-segment confidence; no-transcript videos → clear failure
or captioned-only path, never hallucinated text.

## Actual behavior

- `chunkSizeBytes = 30*128*1024`, `sublist` split, written as mp3.
- `_fetchTranscript`: 2 undocumented transcript URLs + title/meta regex; miss → `_transcribeWithLlm('YouTube video ID: $id...')`.

## Code analysis

- `lib/core/data/extraction/transcription_pipeline.dart:16-17,97-201` (chunking).
- `lib/core/data/extraction/transcription_extractor.dart:192-337` (YouTube).
- `lib/core/data/extraction/asr_engine.dart:110,154-157` — `exp(no_speech_prob)` confidence bug; sequential not parallel.

## Suggested approach

1. Frame-aware chunking (decode boundaries or ffmpeg); validate chunks before ASR.
2. Remove hallucination fallback — return typed failure `transcript_unavailable`.
3. Fix confidence (`avg_logprob`, not `no_speech_prob`); parallelize 30s chunks.
4. Provenance-flag transcripts; tests with real mp3 + caption-less video.
