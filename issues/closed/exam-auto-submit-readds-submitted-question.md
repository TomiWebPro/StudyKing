# Exam auto-submit re-adds the already-submitted current question as skipped

## Severity
Medium — the saved `ExamResult` double-counts a question (inflates `questionResults.length`, `totalSkipped`, and the accuracy denominator) and the results screen lists it twice.

## Affected area
Practice — `lib/features/practice/presentation/screens/exam_session_screen.dart` (`_autoSubmitExam`).

## Description
`_autoSubmitExam` marks every remaining question as skipped with:
```dart
for (final q in _questions.skip(_currentIndex)) {   // :300 — includes the CURRENT question
  _results.add(ExamQuestionResult(
    question: q, userAnswer: null, isCorrect: false,
    timeSpentMs: 0, wasSkipped: true,
  ));
}
```
`_questions.skip(_currentIndex)` **includes** the question at `_currentIndex`. If the timer expires while the student is viewing the feedback of a just-submitted question (`_isSubmitted == true`, `_currentIndex` not yet advanced), that question has already been appended to `_results` with its real answer by `_submitAnswer` (line 233). `_autoSubmitExam` then appends it a **second** time as skipped. The saved `ExamResult` therefore counts the question twice — once answered, once skipped — inflating `questionResults.length`, `totalSkipped`, and the accuracy denominator, and the results screen lists the question twice.

The sibling `_onWillPop` handles this correctly at line 500: `_questions.skip(_currentIndex + (_isSubmitted ? 1 : 0))`.

## Steps to reproduce
1. Start an exam, answer a question and submit (feedback is showing, `_isSubmitted == true`, still on that question).
2. Let the exam timer expire (triggers `_autoSubmitExam`).
3. Open the saved result / results screen.

**Expected vs Actual**

- **Expected:** the just-submitted question appears once (with its real answer); only the *following* unanswered questions are marked skipped.
- **Actual:** the just-submitted question appears twice — once answered, once skipped — inflating the counts and the accuracy denominator.

## Code analysis
- `lib/features/practice/presentation/screens/exam_session_screen.dart:300` — `_questions.skip(_currentIndex)` includes the current (already-submitted) question.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:233` — `_submitAnswer` already added the current question to `_results` with its real answer.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:500` — `_onWillPop` correctly uses `_questions.skip(_currentIndex + (_isSubmitted ? 1 : 0))`.

## Suggested approach
Mirror `_onWillPop`'s guard in `_autoSubmitExam`:
```dart
final start = _currentIndex + (_isSubmitted ? 1 : 0);
for (final q in _questions.skip(start)) { ... }
```
Add a unit/widget test: submit a question (leaving `_currentIndex` on it), fire the timer to auto-submit, and assert the submitted question appears exactly once in `_results` and is not counted as skipped.
