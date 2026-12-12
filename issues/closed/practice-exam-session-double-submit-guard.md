# Practice/Exam session `_submitAnswer` lacks a double-submit guard — double-tap double-counts the attempt

## Severity
Medium — a fast double-tap during the async `recordAttempt` Hive write appends the answer twice and records two mastery attempts, corrupting the session results and the mastery graph.

## Affected area
Practice — `lib/features/practice/presentation/screens/practice_session_screen.dart` (`_submitAnswer`, submit button) and `lib/features/practice/presentation/screens/exam_session_screen.dart` (`_submitAnswer`, submit button).

## Description
Both `_submitAnswer` methods guard only on `_currentAnswer == null` / `_questions.isEmpty` — **not** on `_isSubmitted` — and set `_isSubmitted = true` only *after* the awaited Hive write:

`practice_session_screen.dart`:
```dart
Future<void> _submitAnswer() async {
  if (_currentAnswer == null || _questions.isEmpty) return;   // :316 — no _isSubmitted check
  ...
  _answerRecords.add(PracticeAnswerRecord(...));              // :323 — appended on every call
  ...
  await _masteryRecorder.recordAttempt(...);                  // :335 — async gap (button still enabled)
  ...
  setState(() { _isSubmitted = true; _isFeedbackVisible = true; });  // :349-352 — only now disabled
}
```
The submit button is `onPressed: _currentAnswer != null ? _submitAnswer : null` and is shown under `if (!_isSubmitted)` (`practice_session_screen.dart:760,769`; `exam_session_screen.dart:444,446`). During the `await recordAttempt` (a Hive write), `_isSubmitted` is still `false`, so the button stays shown and enabled. A second tap re-enters `_submitAnswer`: `_currentAnswer` is still non-null (it is only cleared in `_nextQuestion`), so the same answer is appended to `_answerRecords`/`_results` a second time and `recordAttempt` fires a second time — double-counting the attempt in the mastery graph and duplicating the question in the session's topic breakdown/results.

## Steps to reproduce
1. Start a practice/exam session, select an answer.
2. Double-tap the Submit button quickly (within the `recordAttempt` write window).
3. Observe the session results / mastery graph.

**Expected vs Actual**

- **Expected:** the answer is recorded exactly once; a second tap is ignored.
- **Actual:** the answer is appended twice and `recordAttempt` runs twice (duplicate mastery attempt, duplicated result row).

## Code analysis
- `lib/features/practice/presentation/screens/practice_session_screen.dart:316` — guard omits `_isSubmitted`.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:323` — `_answerRecords.add(...)` on every call.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:335` — `await _masteryRecorder.recordAttempt(...)` (async gap).
- `lib/features/practice/presentation/screens/practice_session_screen.dart:349-352` — `_isSubmitted` set only after the await.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:760,769` — button shown under `if (!_isSubmitted)`, enabled while `_currentAnswer != null`.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:228,233,241,252-255,444,446` — identical pattern.

## Suggested approach
Add an `_isSubmitted` (or `_isSubmitting`) guard at the top of `_submitAnswer` and/or disable the button during the write:
```dart
Future<void> _submitAnswer() async {
  if (_currentAnswer == null || _questions.isEmpty || _isSubmitted) return;
  ...
}
```
(Optionally set a `_isSubmitting = true` before the `await` and fold it into the button's `onPressed`.) Add a widget test that taps Submit twice in quick succession and asserts exactly one `PracticeAnswerRecord`/`ExamQuestionResult` and one `recordAttempt` call (hand-written fake `MasteryRecorder`).
