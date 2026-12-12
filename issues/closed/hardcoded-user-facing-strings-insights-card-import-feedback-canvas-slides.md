# Hardcoded English user-facing strings in dashboard insights card, question-bank import feedback, canvas mode selector, and slide tooltips

**Severity:** major
**Affected area:** Dashboard / Questions / Teaching presentation widgets
**Reported by:** codebase audit (same bug class as closed `scanner-hardcoded-strings.md`, new locations)

## Description

Four user-facing locations render hardcoded English strings instead of `AppLocalizations` keys, so es-locale (and any future locale) users see untranslated UI. The project otherwise has ~1,400+ generated keys and near-total ARB parity, making these inconsistent gaps.

### 1. `lib/features/dashboard/presentation/widgets/learning_insights_card.dart` — entire card untranslated (displayed on Dashboard screen, `dashboard_screen.dart:528`)

Every visible string is a literal:
- line 29: `'Learning Style Insights'` (card title)
- line 36: `'Preferred Content'`
- line 43: `'Optimal Session'`
- line 44: `'$optimalMinutes minutes'` — also a locale-unsafe raw number (should use `formatDecimal`/`formatCompactNumber` with `l10n.localeName` per AGENTS.md number-formatting conventions)
- line 50: `'Visual Learner'`
- line 51: `prefersVisual ? 'Yes' : 'No'`
- line 58: `'Spaced Repetition'`
- line 59: `'Highly effective'`

### 2. `lib/features/questions/presentation/question_bank_screen.dart:405-422` — CSV import feedback

- line 408: `'$malformed malformed row(s) skipped'` (SnackBar)
- line 409: `'$skippedConflict duplicate(s) skipped'` (SnackBar)
- line 417: `SnackBarAction(label: 'Details')`
- line 422: `AlertDialog(title: const Text('Details'))`

Sibling code in the same method correctly uses `l10n.questionsCount(saved)` (line 407), making the omission clear.

### 3. `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:273-290` — input-mode selector

`_buildInputModeSelector(AppLocalizations l10n)` receives `l10n` but the `SegmentedButton` segments use literal labels:
- line 280: `label: Text('Draw')`
- line 285: `label: Text('Text')`
- line 290: `label: Text('Math')`

### 4. `lib/features/teaching/presentation/widgets/slides_presentation_widget.dart:196-201` — tooltips

- line 196: `tooltip: _isFullScreen ? 'Exit full screen' : 'Full screen'`
- line 201: `tooltip: 'Slide grid'`

## Steps to reproduce

1. Set the app language to Español.
2. Dashboard: open the Learning Style Insights card → all labels in English.
3. Question bank → import CSV with malformed/duplicate rows → SnackBar, "Details" action and dialog in English.
4. Any handwriting/drawing canvas → segmented control shows "Draw / Text / Math" in English.
5. Teaching slides → long-press fullscreen/grid buttons → English tooltips.

**Expected vs Actual**

- **Expected:** all four locations render strings from `AppLocalizations` (new keys where missing), with locale-aware number formatting for the minutes value.
- **Actual:** hardcoded English everywhere in these locations.

## Code analysis

- `lib/features/dashboard/presentation/widgets/learning_insights_card.dart:29-59` — literals listed above; widget is a plain `StatelessWidget` with `context` available in `build`, so `AppLocalizations.of(context)` is trivially usable.
- `lib/features/questions/presentation/question_bank_screen.dart:405-422` — mixed localized (`l10n.questionsCount`) and literal strings in the same `SnackBar`.
- `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart:273` — `l10n` parameter already in scope, unused for labels.
- `lib/features/teaching/presentation/widgets/slides_presentation_widget.dart:196,201` — `tooltip:` literals.

## Suggested approach

1. Add the missing keys to `lib/l10n/app_en.arb` and `lib/l10n/app_es.arb` (plural-aware where sensible, e.g. `malformedRowsSkipped`/`duplicateRowsSkipped` with count params).
2. Replace the literals; for `learning_insights_card.dart` also switch `'$optimalMinutes minutes'` to `formatDecimal(optimalMinutes.toDouble(), l10n.localeName, minFractionDigits: 0)` + a localized minutes unit.
3. Re-run `flutter gen-l10n` and `flutter analyze` (must stay clean).
