# Question Bank multi-select delete discards every `delete()` Result — failures masked as "N questions deleted"
Status: claimed by issue-fixer-ling at 2026-10-13T08:42:35Z
**Severity:** major
**Affected area:** Questions — `lib/features/questions/presentation/question_bank_screen.dart` (`_deleteSelected`)
**Reported by:** finder pass (sk-finder rules)

## Description

AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. The multi-select delete path (`_deleteSelected`, lines 262-275) loops over the selected ids and awaits `_questionRepo.delete(id)` **discarding every `Future<Result<void>>`**, then unconditionally removes the questions from the on-screen list and shows the `l10n.questionsDeleted(count)` SnackBar:

```dart
final idsToDelete = Set<String>.from(_selectedIds);
for (final id in idsToDelete) {
  await _questionRepo.delete(id);          // line 264 — Result discarded
}
if (mounted) {
  setState(() {
    _allQuestions.removeWhere((q) => _selectedIds.contains(q.id));  // runs regardless
    _selectedIds.clear();
    _selectionMode = false;
  });
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.questionsDeleted(idsToDelete.length))),  // success shown regardless
  );
}
```

`QuestionRepository` extends `Repository<Question>`, and `Repository.delete` (`lib/core/data/repository.dart:97-105`) catches internally and returns `Result.failure` — it **never throws** for box-not-open / disk-full / corrupted-box. So when the questions box is unwritable, every delete returns `Result.failure`, the `await` completes normally, and the UI reports "N questions deleted" while Hive still contains all of them; they reappear on the next `_load()`.

This is the multi-select counterpart of the already-fixed single-delete path in the same file: `_deleteQuestion` (line 187) correctly checks `final result = await _questionRepo.delete(question.id); if (result.isSuccess && mounted) {...}` and only mutates the UI on success. The closed issues `session-history-delete-failure-masked-as-success` and `undo-recreate-discards-create-result` covered other screens/paths; this loop remains.

## Steps to reproduce

1. Open Question Bank with several questions; enter selection mode (Select multiple) and check two questions.
2. Make the questions Hive box unavailable/failing (box not open, disk full) so `Repository.delete` returns `Result.failure`.
3. Tap "Delete selected" and confirm.
4. Observe: both rows disappear, "2 questions deleted" SnackBar appears.
5. Reload the screen (or restart the app): both questions are still there — the deletes never happened, and no error was shown.

**Expected vs Actual**

- **Expected:** each `delete()` `Result` is checked; failed ids stay in the list, failures are logged (`_logger.w`) and surfaced (error SnackBar, e.g. `l10n.somethingWentWrong`), and only successfully deleted questions are removed and counted.
- **Actual:** delete failures are indistinguishable from success; the UI mutates and reports "N questions deleted" while Hive still contains the questions.

## Code analysis

- `lib/features/questions/presentation/question_bank_screen.dart:262-265` — `for (final id in idsToDelete) { await _questionRepo.delete(id); }` — every `Future<Result<void>>` discarded.
- `lib/features/questions/presentation/question_bank_screen.dart:266-275` — `setState` removes all `_selectedIds` from `_allQuestions` and the SnackBar shows `l10n.questionsDeleted(idsToDelete.length)` unconditionally.
- `lib/features/questions/presentation/question_bank_screen.dart:187-188` — the single-delete path in the same file checks the `Result` first, showing the intended pattern.
- `lib/core/data/repository.dart:97-105` — `delete` returns `Result.failure` instead of throwing.

## Suggested approach

```dart
final idsToDelete = Set<String>.from(_selectedIds);
final deletedIds = <String>{};
var failedDeletes = 0;
for (final id in idsToDelete) {
  final deleteResult = await _questionRepo.delete(id);
  if (deleteResult.isFailure) {
    failedDeletes++;
    _logger.w('Failed to delete question $id', deleteResult.error);
  } else {
    deletedIds.add(id);
  }
}
if (!mounted) return;
setState(() {
  _allQuestions.removeWhere((q) => deletedIds.contains(q.id));
  _selectedIds.clear();
  _selectionMode = false;
});
if (failedDeletes > 0) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(l10n.somethingWentWrong),
      backgroundColor: Theme.of(context).colorScheme.error,
    ),
  );
} else {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.questionsDeleted(idsToDelete.length))),
  );
}
```
