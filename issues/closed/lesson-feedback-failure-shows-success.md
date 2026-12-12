# Lesson feedback failure path shows the success "Thanks" message

## Severity
Medium — when feedback submission fails, the user is told "Thanks" and believes their feedback was saved when it was not.

## Affected area
Teaching — `lib/features/teaching/presentation/widgets/lesson_feedback_widget.dart` (`_submitFeedback` failure branch).

## Description
When `submitFeedback` returns a failure, the widget shows a SnackBar with `l10n.feedbackThanks` — the **success** string (the same string used for the submitted state at line 262) — instead of an error message:

```dart
if (result.isFailure) {
  _logger.w('Failed to submit feedback: ${result.error}');
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.feedbackThanks)),   // success string on FAILURE
    );
  }
  return;
}
```

This is a copy-paste logic bug: the user sees the gratitude/success message even though the submission failed, so they believe their feedback was recorded when it was not.

## Steps to reproduce
1. Open a lesson feedback panel and submit feedback while the repository fails (e.g. box not open / network error).
2. Observe the SnackBar.

**Expected vs Actual**

- **Expected:** an error message (e.g. a localized "failed to submit" string, or `l10n.somethingWentWrong`) is shown on failure.
- **Actual:** the success string `l10n.feedbackThanks` is shown on failure.

## Code analysis
- `lib/features/teaching/presentation/widgets/lesson_feedback_widget.dart:63-70` — the `result.isFailure` branch shows `l10n.feedbackThanks`.
- `lib/features/teaching/presentation/widgets/lesson_feedback_widget.dart:262` — `l10n.feedbackThanks` is the success-view string (confirming it is the success message).
- `lib/l10n/generated/app_localizations.dart:10012` — `feedbackThanks` is the "thanks" (success) key; there is no `feedbackFailed` key, but `somethingWentWrong` / `errorOccurred` exist and are used elsewhere (e.g. `exam_session_screen.dart:285`).

## Suggested approach
On failure, show an error string instead of `feedbackThanks` — either reuse `l10n.somethingWentWrong` (or `l10n.errorOccurred`) or add a dedicated `feedbackSubmitFailed` l10n key. E.g.:
```dart
SnackBar(content: Text(l10n.somethingWentWrong)),
```
Add a widget test with a fake `LessonFeedbackRepository` whose `submitFeedback` returns `Result.failure`, asserting the failure SnackBar does not show `feedbackThanks`.
