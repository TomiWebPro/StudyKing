# Lesson block quiz: a whitespace-only answer is marked correct
Status: claimed by issue-fixer-run1 at 2026-10-11T12:14:56Z

## Severity
Low — a student can submit a blank/whitespace answer and see "Correct".

## Affected area
Lessons — `lib/features/lessons/presentation/widgets/lesson_block_card.dart` (`_submitQuiz`)

## Description
Two defects combine to let an empty answer pass:

1. The submit button only checks `isEmpty`, not blankness:
   ```dart
   onPressed: _quizAnswer.isEmpty ? null : _submitQuiz,   // :303
   ```
   A short-answer `TextField` (`onChanged: (v) => setState(() => _quizAnswer = v)`, `:297`) accepts `"   "`, so the button stays enabled for a whitespace-only answer.

2. `_submitQuiz` trims the answer, and when the block has **no** `answerKey` the fallback scoring treats the empty string as contained:
   ```dart
   void _submitQuiz() {
     final answer = _quizAnswer.trim();                     // :356 — "   " → ""
     final answerKey = widget.block.answerKey;
     bool correct;
     if (answerKey.isNotEmpty) {
       final keys = answerKey.split('||').map((k) => k.normalized);
       correct = keys.any((k) => answer.normalized == k));  // :360-361
     } else {
       final content = widget.block.content.normalized;
       final ansLower = answer.normalized;                  // :364 — ""
       final idx = content.indexOf('answer:');
       correct = idx >= 0 && content.substring(idx).contains(ansLower);  // :365-366
     }
   ```
   In Dart, **every** string contains the empty string, so `content.substring(idx).contains('')` is always `true` whenever the content mentions `answer:`. Result: a whitespace-only answer is marked correct.

The `answerKey.isNotEmpty` branch exists precisely because blocks without an answer key are expected (LLM-generated lesson blocks may omit it), so the fallback path is reachable in normal use. (A secondary edge: an `answerKey` with an empty alternative, e.g. `"Paris||"`, also matches a blank answer via `:360-361`.)

## Steps to reproduce
1. Open a lesson block whose quiz content contains "Answer: ..." but whose `answerKey` is empty (LLM-generated blocks can omit it).
2. Type only spaces into the "Your answer" field and tap Submit.

**Expected vs Actual**

- **Expected:** the submit button is disabled for a whitespace-only answer; if it were submitted, it would be marked incorrect.
- **Actual:** the button is enabled, and the blank answer is marked "Correct" (`contains('')` is always true).

## Code analysis
- `lib/features/lessons/presentation/widgets/lesson_block_card.dart:303` — `onPressed: _quizAnswer.isEmpty ? null : _submitQuiz` (whitespace passes).
- `lib/features/lessons/presentation/widgets/lesson_block_card.dart:355-372` — `_submitQuiz`.
- `lib/features/lessons/presentation/widgets/lesson_block_card.dart:356` — `answer = _quizAnswer.trim()` → `''`.
- `lib/features/lessons/presentation/widgets/lesson_block_card.dart:362-366` — fallback branch: `content.substring(idx).contains(ansLower)` with `ansLower == ''` is always true.
- `lib/features/lessons/presentation/widgets/lesson_block_card.dart:360-361` — `answerKey` branch matches blank answers when a key normalizes to `''`.

## Suggested approach
Treat a blank answer as incorrect up front and gate the button on trimmed input:
- `:303`: `onPressed: _quizAnswer.trim().isEmpty ? null : _submitQuiz`.
- `_submitQuiz`: after trimming, `if (answer.normalized.isEmpty) { correct = false; }` (or return early with `correct = false`) before both branches. Add a widget test: pump a block with an empty `answerKey`, enter `"   "`, submit, and assert `l10n.incorrectAnswer` is shown.
