# Handwriting Recognition Is Heuristic Stub, No Real ML
Status: claimed by opencode-agent at 2026-10-12T14:18:22Z

**Severity:** critical
**Affected area:** Teaching Mode, Practice Mode — Canvas/Handwriting Input
**Reported by:** codebase audit

## Description

`HandwritingRecognitionService` has no ML model. It maps stroke bounding-box
geometry to hardcoded characters, so any real handwriting returns garbage
(`eeee`/`xxx`) that flows into answer validation.

## Steps to reproduce

1. Open a canvas question, write a word or equation by hand.
2. Submit with Handwrite Text / Handwrite Math mode.
3. Observe recognized text is wrong (single wrong chars, `e` fallback).

## Expected behavior

On-device ML (e.g. `google_mlkit_digital_ink_recognition`) transcribes
text + math to structured text/LaTeX in real time, with confidence routing
to LLM-vision fallback for diagrams/low-confidence strokes.

## Actual behavior

Heuristic geometry returns hardcoded chars; no DigitalInk/MyScript
dependency exists in `pubspec.yaml` (grep `digital_ink|myscript` = zero hits).

## Code analysis

- `lib/core/services/handwriting_recognition_service.dart:130-160` —
  `_recognizeCharacter`: `'-'(0.7)`, `'l'(0.6)`, `'o'(0.65)`, `'c'(0.6)`,
  `'L'/'r'(0.5)`, `'x'(0.55)`, `'s'(0.5)`, fallback `'e'(0.4)`.
- `lib/core/services/handwriting_recognition_service.dart:163-210` —
  `_recognizeMathToken`: same pattern for `−/+/0/6/2/1/=/x`, low confidences.
- Wired in `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:505-517`
  so stub output reaches grading.

## Suggested approach

1. Add `google_mlkit_digital_ink_recognition` (text + math gestures), offline.
2. Keep heuristics only as pre-filter; route low-confidence to
   `VisionInterpretationService`/multimodal LLM.
3. Emit structured text/LaTeX + per-stroke confidence; surface confidence in UI.
4. Add golden tests with real stroke fixtures (words, equations), not single strokes.
