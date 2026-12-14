# Dependent topic dropdowns crash when the subject changes (no async needed)

Status: claimed by sk-fixer-5h at 2026-12-13T23:25:57Z
## Severity
Critical — user-click-only crash, same `DropdownButton` assertion family as the UploadScreen bug.

## Audit source
Read-only code audit, UI robustness (Dec 2026).

## Affected area
`lib/features/questions/presentation/question_bank_screen.dart:558-575,1018-1035`, `lib/features/practice/presentation/screens/practice_session_screen.dart:1094-1111`.

## Description
```dart
initialValue: selectedTopicId.isEmpty ? null : selectedTopicId,
items: [
  DropdownMenuItem(value: '', child: Text(l10n.none)),
  ..._allTopics.where((t) => selectedSubjectId.isEmpty || t.subjectId == selectedSubjectId).map(... value: t.id ...)),
```

Topic items are filtered by the currently selected subject, but `selectedTopicId` is not cleared consistently when the subject changes (edit dialog L552-555 only resets it in the create-dialog path at L1010-1015; the edit path keeps the old topic). Next build: topic id absent from the filtered items → identical zero-match `DropdownButton` assertion. Triggerable with plain clicks, no async involved.

## How to resolve
1. On every subject change set `selectedTopicId = ''` in both dialogs (create + edit).
2. Belt-and-braces per-build guard: `initialValue: topicsForSubject().any((t) => t.id == selectedTopicId) ? selectedTopicId : null`.
3. Add widget tests: change subject with a topic selected → no assert, topic resets.

## Acceptance criteria
- [ ] Regression tests for both screens pass; manual subject-switch with selected topic shows no red screen.
- [ ] Full `flutter test` passes.

## Related findings
`upload-screen-subject-dropdown-assert`, `dropdown-value-sanitization-family` (same sanitize-every-build helper should cover all three).
