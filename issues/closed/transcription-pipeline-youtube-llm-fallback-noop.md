# YouTube "LLM fallback" in TranscriptionPipeline is a no-op duplicate call
Status: claimed by opencode-issuefixer at 2026-10-12T06:15:34Z

## Severity
Medium — when a YouTube video has no captions, the pipeline logs "falling back to LLM" but re-invokes the identical extractor call with identical arguments; the pipeline's own `LlmService` is never used, so the fallback deterministically fails again and wastes a duplicate transcript-API round trip.

## Affected area
Core ingestion — `lib/core/data/extraction/transcription_pipeline.dart` (`_transcribeYouTube`).

## Description
```dart
final transcriptResult = await _extractor.transcribeVideo(
  rawContent: url,
  sourceUrl: null,
);
if (transcriptResult.text.isNotEmpty) {
  return transcriptResult;
}

if (_llmService != null) {
  _logger.d('Pipeline: YouTube transcript unavailable, falling back to LLM');
  return _extractor.transcribeVideo(rawContent: url, sourceUrl: null);  // identical call
}
```

The "fallback" calls the exact same method with the exact same arguments as the first attempt. It never touches `_llmService` — the field is only null-checked (lines 61 and 226) and is otherwise dead in this class. The extractor's YouTube path (`transcription_extractor.dart`) explicitly does not use an LLM for video URLs ("LLM cannot transcribe video from URL alone") and returns empty text with `youtube_no_transcript`, so the second call deterministically returns the same failure. The debug log is false (no LLM is involved), and a real transcript-API round trip is duplicated for every caption-less YouTube video.

## Steps to reproduce
1. Configure an `LlmService` and construct `TranscriptionPipeline(llmService: llm, extractor: …)`.
2. Call `transcribe(rawContent: 'https://www.youtube.com/watch?v=…')` for a video without a transcript/captions.
3. Observe the debug log "Pipeline: YouTube transcript unavailable, falling back to LLM" — but `LlmService.chat` is never invoked.
4. Observe the final result is the same empty `youtube_no_transcript` failure, after a redundant second `transcribeVideo` network call.

**Expected vs Actual**

- **Expected:** the fallback actually uses `_llmService` (e.g. fetch the video page/description or captions via LLM-assisted extraction) or at minimum does not re-issue the identical failing call; the log message reflects what really happens.
- **Actual:** an identical duplicate call is made; the LLM service is never consulted; the log claims an LLM fallback that does not exist.

## Code analysis
- `lib/core/data/extraction/transcription_pipeline.dart:53-56` — first `transcribeVideo(rawContent: url, sourceUrl: null)`.
- `lib/core/data/extraction/transcription_pipeline.dart:61-64` — "fallback" re-calls `transcribeVideo(rawContent: url, sourceUrl: null)` identically; `_llmService` only null-checked, never called.
- `lib/core/data/extraction/transcription_pipeline.dart:226-228` — `_transcribeUrl` fallback has the same dead `_llmService` null-check (the LLM that handles it lives inside the extractor, not the pipeline).
- `lib/features/ingestion/services/transcription_extractor.dart` (YouTube path) — returns empty text / `youtube_no_transcript` for videos without captions and never consults an LLM for video URLs, making the duplicate call deterministic.

## Suggested approach
Either implement a real LLM fallback (e.g. use `_llmService` to extract a transcript from the video's page content/caption metadata) or remove the dead branch and fix the log message. At minimum, do not re-issue the identical failing call. Add a unit test with a fake extractor that returns empty text and a fake `LlmService` asserting the LLM is actually consulted (or that no duplicate `transcribeVideo` call occurs).
