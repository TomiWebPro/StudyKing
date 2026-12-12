# SubjectDetailScreen discards repo.delete Result — failed subject delete shows "Deleted" snackbar

Status: claimed by opencode-agent at 2026-10-13T19:04:26Z
## Severity
Medium — `_delete` awaits `repo.delete(widget.subject.id)` discarding the `Future<Result<void>>`. `SubjectRepository.delete` catches internally and returns `Result.failure` (never throws), so a failed delete still shows the success SnackBar (`l10n.deleteSubject`) and pops the screen; the subject remains in the repository and reappears on reload.

## Affected area
Subjects — `lib/features/subjects/presentation/subject_detail_screen.dart` (`_delete`, line 378).

## Description
```dart
if (confirmed != true || !mounted) return;
try {
  final repo = await ref.read(subjectsRepositoryProvider.future);
  await repo.delete(widget.subject.id);   // line 378 — Result discarded
  if (!mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.deleteSubject)),   // success shown unconditionally
  );
  Navigator.pop(context);
} catch (e) {
  // unreachable for repository write failures — Repository.delete
  // returns Result.failure instead of throwing
}
```

## Steps to reproduce
1. Open a subject detail screen for an existing subject.
2. Make the subjects Hive box unwritable.
3. Delete the subject and confirm.
4. Observe: a "subject deleted" SnackBar appears and the screen pops, but the subject is still in the repository and reappears on reload.

**Expected vs Actual**

- **Expected:** check `deleteResult.isFailure`, log it, and show the error SnackBar (`l10n.somethingWentWrong`) without popping.
- **Actual:** delete failures are indistinguishable from success.

## Code analysis
- `lib/features/subjects/presentation/subject_detail_screen.dart:378` — `await repo.delete(widget.subject.id);` result discarded.
- `lib/core/data/repository.dart:97-105` — `delete` returns `Result.failure` without throwing, so the `catch` at line 386-392 is dead code for write failures.

## Suggested approach
```dart
final deleteResult = await repo.delete(widget.subject.id);
if (deleteResult.isFailure) {
  _logger.w('Delete subject failed', deleteResult.error);
  if (!mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.somethingWentWrong)),
  );
  return;
}
```
