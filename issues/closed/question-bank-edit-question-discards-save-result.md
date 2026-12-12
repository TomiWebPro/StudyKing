# QuestionBankScreen._editQuestion discards save Result — edit shown but not persisted
Status: claimed by opencode at 2026-10-12T02:34:10Z

## Severity
Medium — the edited question is applied to the in-memory list and the dialog closes as if saved, but a failed Hive write is silently dropped; the edit reverts on the next reload with no error shown.

## Affected area
Questions — `lib/features/questions/presentation/question_bank_screen.dart` (`_editQuestion`, save at line 797).

## Description
`_editQuestion` (starting line 446) builds the edited `Question` from the dialog result and persists it, discarding the `Future<Result<void>>` from `QuestionRepository.save`:

```dart
await _questionRepo.save(question.id, updated);   // line 797 — Result discarded
if (mounted) {
  await Future<void>.delayed(Duration.zero);
  if (!mounted) return;
  setState(() {
    final idx = _allQuestions.indexWhere((q) => q.id == question.id);
    if (idx != -1) _allQuestions[idx] = updated;  // UI shows the edit regardless
  });
}
```

`Repository.save` → `Repository.put` catches every exception internally and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`). There is no `try/catch` around the save at all, so a failed write is silently dropped and the UI then displays `updated` as the question's state. On the next load (or app restart) the question reverts to its pre-edit content — the user's edit is lost with no feedback.

This is the screen-level counterpart of the open `source-repository-create-discards-save-result.md` defect class (repository/pipeline write `Result`s discarded); that issue covers `SourceRepository.create` and `ContentPipeline` call sites only, not `question_bank_screen.dart`.

## Steps to reproduce
1. Open the question bank and edit any question (text/options/markscheme), tap Save.
2. Make the questions Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
3. Observe: the dialog closes and the question list shows the edited content, but reloading the question bank (or restarting the app) shows the old, unedited question.

**Expected vs Actual**

- **Expected:** the save `Result` is checked; on failure the error is logged (`_logger.w`) and surfaced (SnackBar/dialog) and the in-memory list is left untouched.
- **Actual:** save failures are silent; the UI shows the edit as if it were saved.

## Code analysis
- `lib/features/questions/presentation/question_bank_screen.dart:797` — `await _questionRepo.save(question.id, updated);` result discarded (no `try/catch`, no `isFailure` check).
- `lib/features/questions/presentation/question_bank_screen.dart:798-805` — `setState` replaces the question in `_allQuestions` with `updated` regardless of the write outcome.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
```dart
final saveResult = await _questionRepo.save(question.id, updated);
if (saveResult.isFailure) {
  _logger.w('Failed to save edited question ${question.id}', saveResult.error);
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.failedToSaveQuestion(...))),
    );
  }
  return;
}
```
then proceed with the `setState` update. Add a widget test with a fake `QuestionRepository` whose `save` returns `Result.failure`, asserting the list still shows the original question and an error SnackBar appears.
