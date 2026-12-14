# UploadScreen subject dropdown asserts on first build / stale id (live crash)

Status: claimed by sk-fixer-5h at 2026-12-13T23:24:25Z
## Severity
Critical — reproduces the exact assertion seen live: *"There should be exactly one item with [DropdownButton]'s value: subject_… Either zero or 2 or more [DropdownMenuItem]s were detected with the same value"*.

## Audit source
Read-only code audit, UI robustness (Dec 2026). Root-caused from the live exception.

## Affected area
`lib/features/ingestion/presentation/upload_screen.dart` — state init L70-74, loader L99-112, dropdown L729-749. Router passes raw `String?` at `lib/core/routes/app_router.dart:153-181`.

## Description
```dart
// L70-74
void initState() {
  super.initState();
  _selectedSubjectId = widget.preselectedSubjectId;  // may be 'subject_...' and non-empty
  _loadSubjects();
```
```dart
// L99-112
Future<void> _loadSubjects() async {
  final repo = SubjectRepository();
  await repo.init();
  final subjectsResult = await repo.getAll();
  if (mounted) {
    setState(() { _subjects = subjectsResult.data ?? []; });  // no sanitization of _selectedSubjectId
```
```dart
// L729-742
child: DropdownButtonFormField<String>(
  initialValue: _selectedSubjectId,   // stale / not-yet-loaded id
  items: [
    DropdownMenuItem(value: '', child: Text(l10n.none)),
    ..._subjects.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))),
```

Crash mechanism (three variants, same assertion):
1. **Not-yet-loaded id (the live one):** route passes a non-empty `preselectedSubjectId`; `initState` copies it before subjects load; first `build` has `initialValue: 'subject_abc'` while `items` contains only `''` → zero-match assert during build, before `_loadSubjects()` ever completes. No async race needed.
2. **Stale/deleted id:** after load, nothing reconciles `_selectedSubjectId` against the fresh list (deleted id, another student's box, filtered/empty list) → zero-match on the next rebuild.
3. **Duplicate ids:** items built from a raw `_subjects.map` — any two subjects sharing an `id` (re-import, seed script, Hive key/editing bug) trigger the "2 or more" branch.
Aggravator: `initialValue:` (one-shot `FormField` init) instead of per-build `value:`, so the field never self-heals when the list updates. In-repo correct pattern to copy: `api_config_screen.dart:850` (`initialValue: ids.contains(current) ? current : null`).

## How to resolve
1. In `_loadSubjects()` after fetching: if `_selectedSubjectId` is non-empty and not in the fresh list, reset it to `null` (or `''`) inside the same `setState`.
2. In `build()`: dedupe ids (`seenIds` set), build `subjectItems`, compute a sanitized `safeValue` (null unless `''` or in `seenIds`); pass `initialValue: safeValue` — better, switch to `value: safeValue` recomputed each build so late list changes self-heal.
3. Validate `preselectedSubjectId` at the router/caller (`app_router.dart:153-181`).
4. Add widget tests: (a) preselected id with empty/delayed subject list → no assert; (b) deleted id after load → falls back to None; (c) duplicate ids → single item, no assert.

## Acceptance criteria
- [ ] The three crash variants each have a regression widget test; all pass.
- [ ] Manually uploading with a preselected subject, with no subjects, and after deleting a subject shows no red screen.
- [ ] Full `flutter test` passes.

## Related findings
`dependent-topic-dropdowns-stale-value-assert`, `dropdown-value-sanitization-family`.
