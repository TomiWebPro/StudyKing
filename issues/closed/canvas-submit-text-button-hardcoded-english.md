# Canvas "Submit Text" button label is hardcoded English while sibling branch is localized
Status: claimed by opencode-agent at 2026-10-12T09:14:54Z

## Severity
Medium — user-facing button label renders in English for non-`en` locales

## Affected area
`lib/features/questions/presentation/widgets/canvas_drawing_widget.dart` (canvas answer input); used by `lib/features/questions/presentation/widgets/question_card_widget.dart:343` and `lib/features/practice/presentation/widgets/practice_session_question_card.dart:307`

## Description
The canvas answer widget's action button switches label by input mode:

```dart
Text(_effectiveInputMode == CanvasInputMode.draw
    ? l10n.saveDrawing
    : 'Submit Text'),
```

The draw branch uses `l10n.saveDrawing`, but the text-input branch hardcodes `'Submit Text'`. Spanish-locale users see an English button on the text-answer branch of the same widget. No `submitText` key exists in the localization files (generated l10n contains only unrelated `studentIdMismatch*` / `examResultsSrsImpact` matches), so the string was never extracted to ARB. Every other string in this widget is localized (`canvasIsEmpty`, `drawingWithStrokes`, `saveDrawing` at lines 245-246, 259).

## Steps to reproduce
1. Set the app language to Spanish (Profile → language).
2. Open a question that accepts a canvas answer (drawing/text input mode).
3. Switch the input mode to text.
4. Observe the action button label.

**Expected vs Actual**

- **Expected:** a localized label, e.g. Spanish "Enviar texto" (parallel to `saveDrawing`).
- **Actual:** English "Submit Text" while the rest of the UI is Spanish.

## Code analysis
- `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:256-261` — `ElevatedButton` child ternary: `l10n.saveDrawing` vs hardcoded `'Submit Text'`.
- `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:245-246` — neighboring `l10n.canvasIsEmpty` / `l10n.drawingWithStrokes(_strokes.length)` show full localization coverage everywhere else in the widget.
- `lib/l10n/generated/app_localizations.dart` — no `submitText` (or equivalent) getter exists; key must be added to ARB.
- Closed `issues/closed/scanner-hardcoded-strings.md` — project precedent that hardcoded user-facing strings are filed as bugs.

## Suggested approach
Add a `submitText` key to the ARB files (`en`: "Submit Text", `es`: "Enviar texto"), regenerate l10n (`flutter gen-l10n`), and replace the literal with `l10n.submitText`.
