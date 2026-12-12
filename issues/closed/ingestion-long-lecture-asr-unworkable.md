# 2-hour lecture ASR unworkable — byte-split chunks break codecs, whole-file RAM, sequential calls, remote path unchunked
Status: claimed by sk-vision-solidifier at 2026-10-18T12:21:19Z
## Vision ref

`agent_must_read.md` §11 (video/audio integrated) + §104 (production-quality) — a 2h lecture-hall recording must transcribe or fail loudly, not half-transcribe silently.

## Closeness: FRAGILE

Short local files with a key transcribe (direct Whisper `verbose_json` + offsets); 2h files hit four independent scale faults. Segment-drift bug is fixed; the chunking mechanics around it are not.

## Severity

Major — long-lecture transcription unreliable.

## Affected area

- `lib/core/data/extraction/transcription_pipeline.dart`
- `lib/core/data/extraction/transcription_extractor.dart`
- `lib/core/data/extraction/asr_engine.dart`

## Description

- No duration limit anywhere; `_maxAsrFileSizeMb=25`, `_chunkDurationSeconds=30` (`transcription_pipeline.dart:16-17`).
- `_transcribeFileChunked:103-211` loads the whole file into RAM (`:124`, ~115MB for 2h@128kbps), byte-splits assuming 128kB/s (`:125`, not frame-aware — non-first chunks lack headers so ASR likely fails), uses a fixed temp dir (concurrent runs collide), awaits chunks sequentially (`:146-172`, ~240 API calls for 2h), no cancel. Offsets correct (`:143-171`, drift fix confirmed).
- Remote path never chunks: `_transcribeUrl:213-269` full-body download to fixed name + single `transcribeFile` → 25MB API error on long media.
- Extractor-level `_transcribeFile` (`transcription_extractor.dart:123-163`) has no chunking at all (direct ASR → base64→LLM); used when `DocumentExtractor` is built without a pipeline (`document_extractor.dart:55-57,270-276`).
- ASR is remote-only: `WhisperApiAsrEngine` POSTs `whisper-1` (`asr_engine.dart:72-80`), self-hosted base URL allowed (`:32-43`) but no on-device path (`NoopAsrEngine:179-193`); default installs (no `WHISPER_API_KEY`, `app_api_config.dart:9,35,44`) skip ASR → LLM "transcription" of a string. Upload screen warns (`upload_screen.dart:286-293`) but still allows submit → URL-as-content (see companion issue).

## Student impact

A 2h lecture-hall recording (unclear audio, big file) yields partial/empty transcripts after minutes of sequential API calls, or a 25MB API error on remote URLs — then the pipeline continues on the URL string anyway.

## Steps to reproduce

1. Upload a 2h MP3 (>25MB) locally with key / or paste its remote URL.
2. Local: whole-file RAM load + ~240 sequential byte-chunk calls, codec-broken chunks fail.
3. Remote: single Whisper call → size error → `audio_url` stored.

## Expected per vision vs Actual

- **Expected:** frame-aware chunked ASR with parallel/cancel/progress, duration/size precheck with guidance, remote range-fetch chunking, offline or self-hosted option documented, fail-loud when untranscribable.
- **Actual:** byte-split sequential RAM-heavy chunking (local only), unchunked remote, remote-only ASR, silent fallback.

## Code analysis (file:line)

- `lib/core/data/extraction/transcription_pipeline.dart:16-17,50-73,75-211,213-269`.
- `lib/core/data/extraction/transcription_extractor.dart:123-163`.
- `lib/core/data/extraction/asr_engine.dart:9-46,72-80,179-193`.
- `lib/core/constants/app_api_config.dart:9,35,44`.
- `issues/closed/chunked-asr-segment-offset-drift-on-empty-chunk.md:37-46` (drift fixed, mechanics not).

## Solidification criteria

2h lecture transcribes with timestamped segments via frame-aware chunks (or refuses pre-flight with reason + cost estimate); remote URLs chunk-fetch; progress + cancel work; tests cover >25MB local + remote + no-key fail-loud paths.
