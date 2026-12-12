# Media ingestion stores URLs as content — YouTube/remote-audio/URL flows silently produce empty transcripts
Status: claimed by vision-solidifier at 2026-10-20T00:32:30Z (took over from vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §11 (video/audio, online video link, website link integrated into the learning system — not stored as dead strings).

## Closeness: FRAGILE

Local small media with a Whisper key works; everything else degrades to storing the URL as `extractedText`, after which classification/summary/questions run on the URL string as if it were content.

## Severity

BLOCKER — video/URL ingestion untrustworthy by default.

## Affected area

- `lib/features/ingestion/services/document_extractor.dart`
- `lib/core/data/extraction/transcription_extractor.dart`
- `lib/core/data/extraction/transcription_pipeline.dart`
- `lib/features/ingestion/presentation/upload_screen.dart`

## Description

- `_extractVideo:287-301` / `_extractAudio` fallbacks store `text=rawContent` (the URL) with methods `youtube_url/video_url/video_raw/audio_url/audio_raw`. `content_pipeline.dart:253-267` persists it; `textToClassify` treats the URL as non-empty so downstream LLM stages run on a URL string.
- YouTube is captions-or-nothing: `_transcribeYouTube:180-197,224` → `youtube_no_transcript` + error, no audio-download/ASR attempt; fetched page title/desc discarded (`:219`); caption hosts hardcoded to youtubetranscript (`:252-254`).
- No-key installs hallucinate-or-empty: `NoopAsrEngine` skips ASR (`transcription_pipeline.dart:78,216`); `_transcribeWithLlm` sends URL/base64 strings to a chat LLM that cannot hear audio (`transcription_extractor.dart:86,114,150,172,337`).
- Remote files never chunk: `_transcribeUrl` (`transcription_pipeline.dart:213-244,246-269`) downloads the whole body to a fixed temp name then single `transcribeFile` → 2h files hit the 25MB Whisper limit; no size guard, full RAM load.
- Web flow discards its own scrape: `_fetchUrlContent` fills `_contentController` (`upload_screen.dart:185-219`), but `_submitContent:221-225` submits `_urlController.text` when URL mode is on; `_inferSourceType:473-503` never returns `webPage`, so `externalResource/lectureNotes→direct` stores the URL verbatim and `_extractWebPage` (`document_extractor.dart:212-223`) is unreachable from this screen.

## Student impact

Student pastes a YouTube lecture, uploads a 2h hall recording link, or submits a website URL — and gets summaries/questions generated from the URL string, marked `completed`. Content looks processed but is hollow.

## Steps to reproduce

1. Paste a no-caption YouTube URL / 2h remote audio URL / article URL with no key (or long media).
2. Submit → `youtube_url`/`audio_url` stored as text; pipeline completes; questions reference the URL, not the lecture.

## Expected per vision vs Actual

- **Expected:** transcript-or-explicit-failure (never URL-as-content); YouTube audio-fallback or clear "needs captions/key" block; scraped text actually submitted; `webPage` type reachable; size/duration guard with chunked remote fetch.
- **Actual:** silent URL storage; captions-or-nothing; scrape-then-discard wiring bug; unreachable `webPage` path.

## Code analysis (file:line)

- `lib/features/ingestion/services/document_extractor.dart:70-82,212-333`.
- `lib/core/data/extraction/transcription_extractor.dart:86-197,224,252-254,337`.
- `lib/core/data/extraction/transcription_pipeline.dart:50-73,78,213-269`.
- `lib/features/ingestion/presentation/upload_screen.dart:185-225,337-354,387-394,473-503`.
- `lib/features/ingestion/services/content_pipeline.dart:253-267`.

## Solidification criteria

No path persists a URL as `extractedText` (explicit `transcript_missing` failure instead); upload submits scraped text and sets `webPage`; YouTube without captions either audio-fetches or blocks with guidance; 2h remote media chunk-fetches or refuses with a reason; tests assert URL-never-stored invariant.
