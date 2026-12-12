# DifficultyController never resets streaks after an adjustment — difficulty escalates on every answer after the first streak

## Severity
Medium — adaptive difficulty ramps to max within a handful of answers, defeating the adaptive-difficulty design

## Affected area
Practice — `lib/core/utils/difficulty_controller.dart` (`suggestNextDifficulty`, `recordResult`); consumer `lib/features/practice/presentation/screens/practice_session_screen.dart:346-347`

## Description
`recordResult` increments the consecutive-correct/incorrect counters, and `suggestNextDifficulty` bumps the difficulty whenever a counter reaches its threshold — but **the counters are never reset after an adjustment**. Once a student answers `correctStreakThreshold` (default 3) questions correctly in a row, every subsequent correct answer re-satisfies `_consecutiveCorrect >= correctStreakThreshold` and raises the difficulty again. The intended "one level-up per N consecutive correct" becomes "one level-up per correct answer" after the first streak.

Reproduced against the real class (defaults: `correctStreakThreshold: 3`, start difficulty 1):

```
after 3-correct streak: 2        # intended: first level-up
after 4th consecutive correct: 3  # BUG: should still be 2
after 5th consecutive correct: 4  # BUG: should still be 2
after 6th consecutive correct: 5  # BUG: maxed out after 6 answers
```

The same defect applies to the downward direction: after `incorrectStreakThreshold` (default 2) wrong answers, every further wrong answer lowers difficulty again.

The existing test suite never calls `suggestNextDifficulty()` more than once after a streak (`test/core/utils/difficulty_controller_test.dart`), so the runaway escalation is invisible to the tests.

## Steps to reproduce
1. Open a practice session (`practice_session_screen.dart:346-347` calls `recordResult(isCorrect)` then `suggestNextDifficulty()` after every answer).
2. Answer 3 questions correctly in a row (difficulty 1 → 2).
3. Answer 3 more questions correctly in a row.

**Expected vs Actual**

- **Expected:** difficulty stays at 2 until 3 *new* consecutive correct answers accumulate (level-up once per streak of 3).
- **Actual:** difficulty rises to 3, 4, 5 on the 4th, 5th, 6th consecutive correct answers — hitting `maxDifficulty` (5) after just 6 correct answers, after which every question is hardest-level.

## Code analysis
- `lib/core/utils/difficulty_controller.dart:37-44` — `suggestNextDifficulty` adjusts `_currentDifficulty` when a streak counter crosses its threshold but never clears `_consecutiveCorrect`/`_consecutiveIncorrect`, so the condition stays true on every later call.
- `lib/core/utils/difficulty_controller.dart:24-35` — `recordResult` only resets the *opposite* counter; nothing resets the counter that triggered the adjustment.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:346-347` — the production call site: `recordResult` + `suggestNextDifficulty` after every answer, so the bug fires on each answer once a streak is active.
- `test/core/utils/difficulty_controller_test.dart` — all tests call `suggestNextDifficulty()` at most once after building a streak; no test asserts the difficulty is unchanged on the answer immediately following a level-up.

## Suggested approach
Reset the triggering streak counter after an adjustment in `suggestNextDifficulty`:

```dart
int suggestNextDifficulty() {
  if (_consecutiveCorrect >= correctStreakThreshold) {
    _currentDifficulty = _clampDifficulty(_currentDifficulty + 1);
    _consecutiveCorrect = 0;   // streak consumed by this adjustment
  } else if (_consecutiveIncorrect >= incorrectStreakThreshold) {
    _currentDifficulty = _clampDifficulty(_currentDifficulty - 1);
    _consecutiveIncorrect = 0;
  }
  return _currentDifficulty;
}
```

Add a regression test: build a 3-correct streak, assert level-up to 2, then answer 2 more correct and assert difficulty is still 2 (only reaching 3 after a full new 3-streak); mirror for the incorrect streak.
