# `PracticeSessionQuestionCard._pickAndInterpretImage` calls `setState` after awaits without a `mounted` guard
Status: claimed by opencode-fixer at 2026-10-12T03:16:17Z

## Severity
Minor — "setState() called after dispose()" FlutterError (logged in debug, surfaced via `FlutterError.onError` in release); the recognized-text preview/error UI is lost when the card is disposed mid-flight.

## Affected area
Practice — `lib/features/practice/presentation/widgets/practice_session_question_card.dart` (`_pickAndInterpretImage`)

## Description
`_pickAndInterpretImage` awaits two asynchronous operations and then calls `setState()` on **every** non-exception path with **no `mounted` check**:

- `await FilePicker.pickFiles(...)` (line 267) → `setState(() => _isInterpreting = false)` at line 273 (empty-bytes path).
- `await ref.read(visionInterpretationServiceProvider).interpretImage(bytes)` (line 276) → `setState(...)` at line 279 (success path) and line 285 (failure path).

The method's own `catch` block **is** guarded with `if (mounted)` (line 292), which shows the guard was intended — the three success/failure/empty paths that follow the awaits were simply missed.

`interpretImage` is not a trivial local call: `VisionInterpretationService.interpretImage` delegates to `OcrExtractor.extractText`, which in the default `OcrMode.hybrid` falls back to the `LlmOcrEngine` (a network LLM call) for low-confidence on-device OCR, and in `OcrMode.accurate` uses the LLM engine directly. The LLM fallback can take seconds, giving a real window in which the practice session can be exited (exit-confirmation dialog) and the question card disposed while the await is in flight. `FilePicker.pickFiles` is a platform-channel call that likewise completes on user interaction. When the route is popped during either await, the post-await `setState` runs on the disposed `State`.

This is the same defect class as the open `question-input-widgets-setstate-after-await-unmounted.md`, which covers `audio_recording_widget.dart`, `file_upload_widget.dart`, and `question_card_widget.dart` — but **not** this file, so it is a distinct, un-filed instance.

## Steps to reproduce
1. Start a practice session containing a `canvas` question (the image-interpret affordance lives on the canvas question card).
2. Tap the image/interpret button to launch `_pickAndInterpretImage`, then trigger the OCR path (so `interpretImage` runs).
3. While the OCR/LLM interpretation (or the file picker) is still in flight, open the exit confirmation and confirm exit so the practice session route pops.
4. When the awaited call completes, the unguarded `setState` at line 273/279/285 runs on the disposed `State`.

**Expected vs Actual**

- **Expected:** post-await `setState` calls are guarded with `if (!mounted) return;` (or `if (mounted)`), matching the `catch` block at line 292 in the same method and the guarded exam/practice session screens.
- **Actual:** `setState` runs unconditionally after the awaits; on a disposed widget this throws/logs "setState() called after dispose()".

## Code analysis
- `lib/features/practice/presentation/widgets/practice_session_question_card.dart:267` — `await FilePicker.pickFiles(...)` (platform-channel async gap).
- `lib/features/practice/presentation/widgets/practice_session_question_card.dart:273` — `setState(() => _isInterpreting = false)` after the await, no `mounted` check (empty-bytes path).
- `lib/features/practice/presentation/widgets/practice_session_question_card.dart:276` — `await ...interpretImage(bytes)` (OCR; LLM-backed in `OcrMode.accurate`/hybrid-low-confidence — see `lib/core/services/vision_interpretation_service.dart:24` and `lib/core/data/extraction/ocr_extractor.dart:63-72,107-121`).
- `lib/features/practice/presentation/widgets/practice_session_question_card.dart:279-282` — success-path `setState` after the await, unguarded.
- `lib/features/practice/presentation/widgets/practice_session_question_card.dart:285-288` — failure-path `setState` after the await, unguarded.
- `lib/features/practice/presentation/widgets/practice_session_question_card.dart:292` — the `catch` block **does** guard with `if (mounted)`, proving the guard was intended for the whole method.
- Reference (already-correct sibling coverage): `issues/open/question-input-widgets-setstate-after-await-unmounted.md` covers `audio_recording_widget.dart`, `file_upload_widget.dart`, `question_card_widget.dart` only.

## Suggested approach
Add `if (!mounted) return;` immediately after each `await` (before the `setState` at lines 273, 279, and 285), or wrap each `setState` in `if (mounted)`. A widget test that disposes the card while a fake `interpretImage`/file-picker future is pending (then completes the future) would catch the regression, mirroring the pattern suggested in the sibling issue.
