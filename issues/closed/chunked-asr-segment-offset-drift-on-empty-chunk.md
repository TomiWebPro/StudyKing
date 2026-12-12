# Chunked ASR Segment Offsets Drift When a Chunk Yields No Text
Status: claimed by opencode-agent at 2026-10-13T03:25:39Z
**Severity:** minor (latent — needs a >~30MB file with a silent/noise/failed chunk)
**Affected area:** Ingestion — Audio/Video Transcription (chunked ASR)
**Reported by:** sk-fixer inline pass

## Description

`TranscriptionPipeline._transcribeChunked` advances the
chunk timeline offset (`totalOffset += _chunkDurationSeconds`)
only when a chunk produces text (`asrResult.text.isNotEmpty`).
A chunk that yields no text — silence, noise, or a transient
per-chunk ASR failure — therefore does not occupy its slice of
the timeline, so every later segment's `startSeconds` /
`endSeconds` shift earlier by one chunk duration, and the
returned `durationSeconds` under-counts by the same amount.

## Steps to reproduce

1. Transcribe an audio file large enough to be split into
   multiple 30s chunks (`> _chunkDurationSeconds * 128 * 1024`
   bytes, i.e. roughly >30MB at 128kbps).
2. Make one middle chunk return no text (silence, noise, or a
   transient ASR failure on that slice).
3. Inspect the returned segments: a segment that physically
   starts at 60s is reported as starting at 30s, and
   `durationSeconds` is one chunk short.

## Expected behavior

Every chunk occupies its own slice of the timeline whether or
not it yields text, so segment timestamps and the total
duration reflect the true media timeline.

## Actual behavior

`totalOffset += _chunkDurationSeconds` sits inside the
`if (asrResult.text.isNotEmpty)` block, so empty chunks
advance nothing and all subsequent segments drift earlier.

## Code analysis

- `lib/core/data/extraction/transcription_pipeline.dart:146-172`
  (HEAD) — the chunk loop; line 166 increments `totalOffset`
  only inside the `if (asrResult.text.isNotEmpty)` guard at
  line 148.
- `durationSeconds: totalOffset.toInt()` (line ~188) inherits
  the under-count.

## Suggested approach

Move `totalOffset += _chunkDurationSeconds` out of the
`if (asrResult.text.isNotEmpty)` block so the offset advances
once per chunk position. Regression test: a multi-chunk input
where one middle chunk returns empty text must keep the next
chunk's segment at its true offset (e.g. 60s, not 30s) and
report the full `chunks * _chunkDurationSeconds` duration.
