# Source detail delete-Undo discards `create()`'s Result — silent undo failure (source stays gone on reload)
Status: claimed by opencode-fixer at 2026-10-13T09:43:44Z
**Severity:** low-medium
**Affected area:** Ingestion — `lib/features/ingestion/presentation/source_detail_screen.dart` (`_confirmDelete` Undo)
**Reported by:** finder pass (sk-finder rules)

## Description

AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. The delete-Undo action recreates the deleted source but discards the `Future<Result<void>>` from `create` (lines 673-675):

```dart
action: SnackBarAction(
  label: l10n.undo,
  onPressed: () async {
    await _sourceRepo.create(source);   // line 674 — Result discarded, no feedback
  },
),
```

`SourceRepository.create` returns `Future<Result<void>>` and `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure` — it never throws. So when the sources box is unwritable, the recreate silently fails: the user pressed Undo, nothing is restored, no error is shown, and after reload the source is still gone.

The closed `undo-recreate-discards-create-result` issue fixed this exact pattern in `question_bank_screen.dart:198` and `content_library_screen.dart:230`; this third call site (`source_detail_screen.dart:674`) was not covered.

## Steps to reproduce

1. Open a source's detail page; delete it and confirm (row navigates back, "Source deleted" SnackBar with Undo appears).
2. Make the sources Hive box unavailable/failing so `Repository.put` returns `Result.failure`.
3. Press Undo.
4. Observe: nothing happens, no error is shown; the source is not restored (reload confirms it is still deleted).

**Expected vs Actual**

- **Expected:** the `create` `Result` is checked; on failure the error is logged (`_logger.w`) and a failure SnackBar (`l10n.somethingWentWrong`) is shown.
- **Actual:** recreate failures are completely silent.

## Code analysis

- `lib/features/ingestion/presentation/source_detail_screen.dart:673-675` — Undo `onPressed` discards `await _sourceRepo.create(source)`.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach

```dart
onPressed: () async {
  final recreateResult = await _sourceRepo.create(source);
  if (recreateResult.isFailure) {
    _logger.w('Failed to restore deleted source ${source.id}', recreateResult.error);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
    }
  }
},
```
