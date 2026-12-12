# Canvas-type answers are always graded incorrect (`validateStatic` passes `[]` instead of the answer)

**Severity:** major
**Affected area:** Practice / answer validation — `lib/core/services/answer_validation_service.dart` (`validateStatic`, `QuestionType.canvas` branch)
**Reported by:** codebase audit

## Description

`QuestionAnswerValidator.validateStatic` dispatches on question type. For `QuestionType.canvas` it calls:

```dart
case QuestionType.canvas:
  return validateCanvasDrawing([], markscheme, messages: msgs);
```

The student's `answer` (which carries the canvas drawing payload, same as the `graphDrawing` branch right below it passes `answer`) is discarded and an **empty list** is passed instead. `validateCanvasDrawing` starts with:

```dart
if (canvasData.isEmpty) {
  return ValidationResult(isCorrect: false, explanation: msgs.noDrawingDetected);
}
```

so every canvas answer is graded `isCorrect: false` with the "no drawing detected" explanation, regardless of what the student drew.

## Steps to reproduce

1. Create/answer a `QuestionType.canvas` question through the normal practice flow (which validates via `QuestionAnswerValidator.validate` → `validateStatic`).
2. Submit any non-empty canvas drawing.

**Expected vs Actual**

- **Expected:** the drawing payload in `answer` is parsed and validated (mirroring `validateGraphDrawing(answer, ...)`), yielding a correct/incorrect verdict based on the drawing.
- **Actual:** `isCorrect: false`, explanation "no drawing detected" — every canvas answer is marked wrong.

## Code analysis

- `lib/core/services/answer_validation_service.dart:388-389` — `case QuestionType.canvas: return validateCanvasDrawing([], markscheme, messages: msgs);` — literal `[]` instead of the parsed `answer`.
- `lib/core/services/answer_validation_service.dart:513-517` — `validateCanvasDrawing` returns `isCorrect: false` / `noDrawingDetected` for empty input, so the empty-list argument guarantees failure.
- `lib/core/services/answer_validation_service.dart:392-393` — the sibling `graphDrawing` branch correctly passes `answer` (base64 JSON), showing the intended pattern.
- `lib/core/services/answer_validation_service.dart:66` and `:373` — entry points that route canvas answers through `validateStatic`.

## Suggested approach

Parse the canvas payload from `answer` the same way `validateGraphDrawing` does (base64-decode → JSON → list of stroke maps) and pass the decoded list to `validateCanvasDrawing`, e.g. extract a shared `_decodeCanvasPayload(String answer)` helper used by both branches. Add unit tests: a valid canvas answer should not return `noDrawingDetected`, and grading should reflect the decoded drawing data.
