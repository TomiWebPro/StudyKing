# Retry variant is inserted at the wrong position (index read after an async gap)
Status: claimed by opencode-agent at 2026-10-11T13:37:57Z

## Severity
Low-Medium — the retry variant can land one or more questions too late (or before the question it should retry) if the student navigates during the async lookup.

## Affected area
Practice — `lib/features/practice/presentation/screens/practice_session_screen.dart` (`_submitAnswer`, `_maybeQueueRetryVariant`).

## Description
`_submitAnswer` fires `_maybeQueueRetryVariant(question)` **without awaiting** it (`:332`). `_maybeQueueRetryVariant` then awaits `selectVariantForRetry` (an async repo read) and only afterwards inserts the variant using the **current** `_currentIndex`:

```dart
Future<void> _maybeQueueRetryVariant(Question question) async {
  if (question.variantIds.isEmpty) return;
  if (_currentIndex >= _questions.length - 1) {
    // Nothing follows; queue after the last question.   (no-op block)
  }
  final result = await _variantService.selectVariantForRetry(question);  // async gap
  ...
  setState(() {
    _queuedVariantIds.add(variant.id);
    _questions.insert(_currentIndex + 1, variant);   // :388 — index at completion time
  });
}
```

The method's contract (doc comment `:371-375`) is to insert the variant "immediately after the current question", but `_currentIndex` is read at **completion** time, not call time. If the student taps Next before the await resolves, `_currentIndex` has advanced and the variant is inserted one (or more) questions too late; if they tap Back, it lands *before* the question it is supposed to retry. (The `if (_currentIndex >= _questions.length - 1)` block at `:378-380` is also an empty no-op.)

## Steps to reproduce
1. Start a practice session with a question that has linked variants (`Question.variantIds`).
2. Answer it incorrectly (triggers `_maybeQueueRetryVariant`).
3. Immediately tap Next (or Back) before the async variant lookup resolves.
4. Observe where the retry variant appears in the question order.

**Expected vs Actual**

- **Expected:** the variant is inserted immediately after the question that was just answered.
- **Actual:** the variant is inserted after whatever question is current when the async lookup completes (too late after Next, too early after Back).

## Code analysis
- `lib/features/practice/presentation/screens/practice_session_screen.dart:332` — `_maybeQueueRetryVariant(question)` is not awaited.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:381` — `await _variantService.selectVariantForRetry(question)` (async gap).
- `lib/features/practice/presentation/screens/practice_session_screen.dart:388` — `_questions.insert(_currentIndex + 1, variant)` reads `_currentIndex` after the gap.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:371-375` — doc comment states the "immediately after the current question" contract.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:378-380` — empty no-op guard block.

## Suggested approach
Capture the insert index at call time (before the await) and use it for the insert:
```dart
Future<void> _maybeQueueRetryVariant(Question question) async {
  if (question.variantIds.isEmpty) return;
  final insertAt = _currentIndex + 1;                 // captured now
  final result = await _variantService.selectVariantForRetry(question);
  if (result.isFailure || !mounted) return;
  ...
  _questions.insert(insertAt.clamp(0, _questions.length), variant);
}
```
Add a test that triggers a retry variant and navigates before the async completes, asserting the variant lands immediately after the intended question.
