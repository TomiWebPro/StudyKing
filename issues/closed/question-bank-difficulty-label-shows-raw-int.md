# Question bank & source detail show "Difficulty: 1/2/3" instead of "Easy/Medium/Hard"

**Severity:** minor
**Affected area:** Questions / Ingestion — `lib/features/questions/presentation/question_bank_screen.dart`, `lib/features/ingestion/presentation/source_detail_screen.dart`
**Reported by:** codebase audit

## Description

`Question.difficulty` is an `int` in the range 1–3 (`lib/core/data/models/question_model.dart:18-19`, `@HiveField(3, defaultValue: 1)`). Two call sites pass the raw integer (`q.difficulty.toString()` → `"1"`, `"2"`, `"3"`) into `l10n.difficultyLabel(level)`, which is simply `'Difficulty: $level'` (`lib/l10n/generated/app_localizations_en.dart:1242-1244`, `app_es.arb` `'Dificultad: $level'`). As a result the question-bank list chips and the source-detail question subtitles render "Difficulty: 1" / "Dificultad: 2" instead of the localized word "Easy" / "Medium" / "Hard". The correct int→word mapping already exists in the sibling widget `question_card_widget.dart` (`_difficultyLabel`, lines 552-563), so this is an inconsistency/wrong display, not a missing feature.

## Steps to reproduce

1. Open the Question Bank screen (any subject with questions).
2. Observe the per-question chip below each question text: it reads "Difficulty: 1" (or 2/3) rather than "Difficulty: Easy" (etc.).
3. Open any ingested source's detail screen and look at a question subtitle: it reads "<Type> — Difficulty: 1" instead of the localized difficulty word.
4. Switch locale to Spanish: chips read "Dificultad: 1".

## Expected vs Actual

- **Expected:** the chip/subtitle shows the localized difficulty word, e.g. "Difficulty: Easy" / "Dificultad: Fácil", matching the question card widget.
- **Actual:** the raw difficulty integer is interpolated, producing "Difficulty: 1" / "Dificultad: 1".

## Code analysis

- `lib/features/questions/presentation/question_bank_screen.dart:1353` — `_smallChip(l10n.difficultyLabel(q.difficulty.toString()), theme)`: `q.difficulty` is an `int` (1–3), so `difficultyLabel` receives `"1"`/`"2"`/`"3"`.
- `lib/features/ingestion/presentation/source_detail_screen.dart:493` — `q.difficultyText ?? l10n.difficultyLabel(q.difficulty.toString())`: same raw-int interpolation when `difficultyText` is null.
- `lib/core/data/models/question_model.dart:18-19` — `@HiveField(3, defaultValue: 1) final int difficulty;` confirms the 1–3 int representation.
- `lib/l10n/generated/app_localizations_en.dart:1242-1244` — `difficultyLabel(String level) => 'Difficulty: $level'` (no int→word mapping; the parameter is meant to be an already-localized word).
- `lib/features/questions/presentation/widgets/question_card_widget.dart:552-563` — the correct reference implementation: `_difficultyLabel(int value, l10n)` maps `1 → l10n.easy`, `2 → l10n.difficultyMedium`, `3 → l10n.hard`, and `question_card_widget.dart:120` calls `l10n.difficultyLabel(_difficultyLabel(widget.question.difficulty, l10n))`.

## Suggested approach

1. Add a shared helper (or reuse the one from `question_card_widget.dart` — consider extracting it to `lib/core/utils/label_helpers.dart` next to `questionTypeLabel`) that maps the 1–3 int difficulty to the localized word, with a fallback for out-of-range values.
2. Use it at `question_bank_screen.dart:1353` and `source_detail_screen.dart:493` in place of `q.difficulty.toString()`.
3. Verify with `flutter analyze` (must stay clean), the l10n coverage script, and the existing question-bank / source-detail tests.
