# Voice Service Dead on Desktop, No Streaming or Barge-In
Status: claimed by opencode-issue-fixer at 2026-10-12T16:57:15Z

**Severity:** major
**Affected area:** Teaching — Voice Tutor Conversation
**Reported by:** codebase audit

## Description

Voice vision (conversational tutor, STT+TTS back-and-forth, interrupt)
is unavailable on Linux/Windows and has no streaming ASR or barge-in
anywhere. Desktop dev/test = no voice at all.

## Steps to reproduce

1. Run on Linux/Windows, start tutor voice mode.
2. `startListening()` → `Result.failure('Speech engine not available')`.

## Expected behavior

Cross-platform voice: streaming STT, TTS with barge-in/interrupt, platform
fallbacks (e.g. cloud ASR on desktop), configurable rate/voice.

## Actual behavior

- `_isPlatformSupported`: linux/windows → false; init skipped, `_isAvailable=false`.
- `speak()` blocked while listening; `setSpeechRate(0.5)` hardcoded.

## Code analysis

- `lib/core/services/voice_service.dart:48-64` — platform gate + skipped init.
- `lib/core/services/voice_service.dart:124-128` — `startListening` failure.
- `lib/core/services/voice_service.dart:215-218` — no barge-in.
- `lib/core/constants/timeouts.dart` — `voiceListen 60s / voicePractice 15s / voicePause 3s` fixed.

## Suggested approach

1. Add desktop fallback (cloud STT/TTS, e.g. Whisper API + provider TTS) when on-device STT missing.
2. Streaming partials + barge-in (cancel TTS on speech start).
3. Expose rate/voice/limits in settings; per-platform capability matrix in docs.
4. Mark related closed issue `voice-service-speech-to-text-unsupported-on-linux` as partial.
