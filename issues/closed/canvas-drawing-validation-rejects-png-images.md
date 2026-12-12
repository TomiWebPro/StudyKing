# Canvas/graph drawing answers submitted as PNG images always fail validation ("Invalid drawing data")

Status: claimed by tomi@Automation:pid3407532 at 2026-10-15T18:59:18Z
## Vision ref

`agent_must_read.md` §21 — "handwritten/drawn responses on canvas";
§22 — "vision-based interpretation of student work"; §40 — "interpret handwritten work";
§41 — "provide immediate corrective feedback".

## Closeness

**DRIFTING** — the canvas widget can render a student's drawing to PNG and submit
it, and the validation service already has `isImageData(...)` to detect PNG/JPEG.
But the shared decoder `_decodeDrawingPayload` never consults that check: it
unconditionally runs `utf8.decode(decoded)` on the raw bytes. PNG/JPEG bytes are
not valid UTF-8, so `utf8.decode` throws `FormatException`, the catch block
returns "Invalid drawing data", and the student's drawing is falsely marked
wrong — regardless of what they drew. The capability is **degrading toward
missing** as soon as a student actually draws and submits.

## Severity

Major — every canvas or graph-drawing submission is scored incorrect with
"Invalid drawing data", directly blocking the "drawn responses on canvas"
vision journey.

## Affected area

`lib/core/services/answer_validation_service.dart` —
`QuestionAnswerValidator._decodeDrawingPayload` (lines 587–595), used by both
`validateCanvasAnswer` (line 566) and `validateGraphDrawing` (line 549).

## Description

`CanvasDrawingWidget._handleSave` (draw mode, and handwrite-fallback) calls
`_generateDrawingData()` which renders the widget to a **PNG** `Uint8List`, then
the question-card callback does `onAnswerSelected(base64Encode(data))` — so the
submitted answer is a **base64-encoded PNG**.

`AnswerValidationService.isImageData` already detects this:
```dart
bool isImageData(String answer) { ... final isPng = decoded[0] == 0x89 ...; ... }
```
But `_decodeDrawingPayload` ignores it:
```dart
final decoded = base64Decode(answer);
final jsonStr = utf8.decode(decoded);   // ← throws on PNG bytes
final data = jsonDecode(jsonStr);
```

For a PNG submission `utf8.decode` throws *before* any JSON parsing, the
exception propagates to the `try/catch` in `validateCanvasAnswer` /
`validateGraphDrawing`, and both return `isCorrect: false` with
"Invalid drawing data".

## Steps to reproduce

1. In practice/exam mode, open a `QuestionType.canvas` or `QuestionType.graphDrawing`
   question.
2. Draw anything on the canvas (draw mode, not hand-write text).
3. Save → submit.
4. Observe: validation returns `isCorrect: false, explanation: 'Invalid drawing data'`,
   even though a legitimate drawing was submitted.

## Expected vs Actual

- **Expected**: a PNG/JPEG image answer is recognized as a valid drawing
  submission (same as a non-empty JSON stroke payload), returning
  `isCorrect: true, explanation: 'Drawing detected.'` / "drawingDetected"
  so the student is not falsely penalised. Actual LLM grading of the
  drawing shape is a separate (`evaluateRichAnswer`) concern.
- **Actual**: `isCorrect: false, explanation: 'Invalid drawing data'` for
  every PNG/JPEG drawing submission.

## Code analysis

- `lib/core/services/answer_validation_service.dart:587-595` —
  `_decodeDrawingPayload` decodes base64 → `utf8.decode` (throws on binary
  PNG/JPEG) → `jsonDecode`. No image-type guard.
- `lib/core/services/answer_validation_service.dart:143-155` —
  `AnswerValidationService.isImageData` already has the PNG/JPEG magic-byte
  check, but `_decodeDrawingPayload` (a `static` on `QuestionAnswerValidator`)
  cannot call it and does not replicate it.
- `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:613-619`
  — `_generateDrawingData` returns PNG bytes; `onDrawingComplete` is wired to
  `base64Encode(data)` in `practice_session_question_card.dart:197,310`.
- `lib/core/services/answer_validation_service.dart:570-574` —
  `validateCanvasAnswer` casts `_decodeDrawingPayload` output to
  `List<Map<String, dynamic>>`; for PNG input the throw happens earlier in
  `_decodeDrawingPayload`.
- `test/core/services/answer_validation_service_test.dart:654-663` — valid
  canvas payload (JSON strokes) passes; no test covers a PNG image payload,
  so the regression is untested.

## Solidification criteria

A PNG/JPEG image submitted as a canvas or graph-drawing answer is recognised
as a valid drawing (not "Invalid drawing data"). Existing tests for JSON-stroke
payloads, empty answers, invalid base64, and malformed-elements continue to
pass. New tests assert that PNG/JPEG image payloads yield
`isCorrect: true, explanation contains 'Drawing detected'`.
