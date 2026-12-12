# Delete-Undo recreate discards `create()`'s `Result` — item re-added to the UI even when the write failed (reverts on reload)
Status: claimed by issue-fixer-ling at 2026-10-12T03:43:11Z

## Severity
Low-medium — after deleting an item and pressing Undo, the item reappears in the on-screen list even when the recreate write failed; on reload the item is gone again (still deleted), with no error shown.

## Affected area
Questions / Ingestion — `lib/features/questions/presentation/question_bank_screen.dart` (`_deleteQuestion` Undo, line 198) and `lib/features/ingestion/presentation/content_library_screen.dart` (`_deleteSource` Undo, line 230).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. Both screens implement Undo by recreating the deleted model, but discard the `Future<Result<void>>` from `create` and mutate the UI list unconditionally:

```dart
// question_bank_screen.dart:196-201
onPressed: () async {
  await _questionRepo.create(question);          // line 198 — result discarded
  if (mounted) setState(() => _allQuestions.add(question));  // runs regardless
},

// content_library_screen.dart:228-236
onPressed: () async {
  await _sourceRepo.create(source);              // line 230 — result discarded
  if (mounted) {
    setState(() {
      _sources.add(source);                      // runs regardless
    });
  }
},
```

`QuestionRepository.create` and `SourceRepository.create` return `Future<Result<void>>`, and `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure` — it never throws. So when the respective box is unwritable, the recreate silently fails while the item is added back to the visible list, showing the opposite of the persisted state.

The closed `session-history-delete-failure-masked-as-success.md` issue covered the same Undo pattern in `SessionHistoryScreen`; these two call sites remain. (The open `question-bank-edit-question-discards-save-result.md` issue covers the *edit* save in the same file, not this Undo recreate.)

## Steps to reproduce
1. Make the questions (or sources) Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. Delete a question (or source) and confirm; the row disappears and a "deleted" SnackBar with Undo appears.
3. Press Undo.
4. Observe: the row reappears in the list, but after reload (or `_loadQuestions()`/`_loadSources()`) it is gone again — the recreate never persisted — with no error shown.

**Expected vs Actual**

- **Expected:** the `create` `Result` is checked; on failure the error is logged (`_logger.w`) and a failure SnackBar is shown, and the item is not added back to the list.
- **Actual:** recreate failures are silent; the UI shows the item as restored while Hive still lacks it.

## Code analysis
- `lib/features/questions/presentation/question_bank_screen.dart:198` — `await _questionRepo.create(question);` result discarded; `setState` adds the question back at line 199 regardless.
- `lib/features/ingestion/presentation/content_library_screen.dart:230` — `await _sourceRepo.create(source);` result discarded; `setState` adds the source back at lines 232-234 regardless.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
```dart
final recreateResult = await _questionRepo.create(question);
if (recreateResult.isFailure) {
  _logger.w('Failed to restore deleted question', recreateResult.error);
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.somethingWentWrong)),
    );
  }
  return;
}
if (mounted) setState(() => _allQuestions.add(question));
```
(same pattern for `_sourceRepo.create(source)` in `content_library_screen.dart`).
