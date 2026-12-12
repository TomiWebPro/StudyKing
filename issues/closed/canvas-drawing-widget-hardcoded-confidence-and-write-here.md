# Canvas drawing widget: hardcoded "confidence" label and "Write here" placeholder
Status: claimed by opencode-agent at 2026-10-12T08:47:36Z

## Severity
Medium — two user-facing strings render in English for non-`en` locales

## Affected area
`lib/features/questions/presentation/widgets/canvas_drawing_widget.dart` (canvas answer input); used by `lib/features/questions/presentation/widgets/question_card_widget.dart:343` and `lib/features/practice/presentation/widgets/practice_session_question_card.dart:307`

## Description
Two hardcoded English strings remain in the canvas widget alongside properly localized siblings:

1. **Recognition-confidence badge** (`:194`):
   ```dart
   Text('${(_recognitionConfidence * 100).round()}% confidence', ...)
   ```
   The word "confidence" is hardcoded although the key exists — `l10n.confidence` (`app_localizations.dart:3817`; en `'Confidence'` at `app_localizations_en.dart:2207`, es `'Confianza'` at `app_localizations_es.dart:2230`, documented as "Label for confidence stat"). The number itself is int-safe (`round()` — no decimal-separator issue).

2. **Empty-canvas placeholder** (`:214`):
   ```dart
   _effectiveInputMode == CanvasInputMode.draw ? l10n.drawHere : 'Write here',
   ```
   The draw branch uses `l10n.drawHere`, but the handwriteMath branch hardcodes `'Write here'`; no `writeHere` key exists in either ARB (only `drawHere` at `app_localizations.dart:2265`).

Every other string in this widget is localized (`canvasIsEmpty`, `drawingWithStrokes`, `saveDrawing`, `drawHere`), making these two inconsistent. (A third string, the `'Submit Text'` button label at `:260`, is covered in `canvas-submit-text-button-hardcoded-english.md`.)

## Steps to reproduce
1. Set the app language to Spanish (Profile → language).
2. Open a question that accepts a canvas answer.
3. For (1): trigger handwrite-math recognition — the confidence badge shows e.g. "85% confidence".
4. For (2): switch input mode to handwrite math with an empty canvas — the placeholder shows "Write here".

**Expected vs Actual**

- **Expected:** "85% Confianza" and "Escriba aquí" (or equivalent).
- **Actual:** "85% confidence" and "Write here" while the rest of the UI is Spanish.

## Code analysis
- `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:194` — hardcoded `'…% confidence'`; `l10n.confidence` exists and is unused here.
- `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:212-215` — ternary localizes the draw branch (`l10n.drawHere`) but hardcodes the text branch (`'Write here'`).
- `lib/l10n/generated/app_localizations.dart:3817` (`confidence`) and `:2265` (`drawHere`) — the existing keys; no `writeHere` key exists.
- Closed `issues/closed/scanner-hardcoded-strings.md` — project precedent that hardcoded user-facing strings are filed as bugs.

## Suggested approach
(1) Change `:194` to `'${(_recognitionConfidence * 100).round()}% ${l10n.confidence}'`. (2) Add a `writeHere` key to the ARB files (en "Write here", es "Escriba aquí"), regenerate l10n, and use `l10n.writeHere` at `:214`.
