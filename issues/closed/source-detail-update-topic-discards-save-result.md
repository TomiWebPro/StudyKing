# SourceDetailScreen._updateTopic discards save Result — topic reassignment shown but not persisted
Status: claimed by opencode-agent at 2026-10-11T23:14:14Z

## Severity
Medium — picking a topic for a source updates the on-screen state as if saved, but a failed Hive write is silently dropped; the topic assignment reverts on the next load with no error shown.

## Affected area
Ingestion — `lib/features/ingestion/presentation/source_detail_screen.dart` (`_updateTopic`, line 216; save at line 220; caller `_showTopicPicker` at lines 581-603).

## Description
`_updateTopic` persists the source's new topic assignment, discarding the `Future<Result<void>>` from `SourceRepository.save`, then immediately applies the change to the widget state:

```dart
Future<void> _updateTopic(String? topicId) async {
  final source = _source;
  if (source == null || topicId == null) return;
  final updated = source.copyWith(topicId: topicId);
  await _sourceRepo.save(widget.sourceId, updated);   // line 220 — Result discarded
  if (mounted) setState(() => _source = updated);      // line 221 — UI shows the new topic
}
```

`Repository.save` → `Repository.put` catches every exception internally and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`). There is no `try/catch` and no `isFailure` check, so a failed write is silently dropped while the detail screen shows the newly selected topic. On the next load the source reverts to its previous topic — the reassignment is lost with no feedback, and any downstream processing keyed to the topic (practise/questions generation) targets the wrong topic silently.

The open `source-repository-create-discards-save-result.md` issue covers `SourceRepository.create` and the `ContentPipeline` per-stage saves (`content_pipeline.dart:218,245,288,446`) but not this screen-level `_updateTopic` call site.

## Steps to reproduce
1. Open a source's detail screen and tap the topic picker (bottom sheet listing topics).
2. Make the sources Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
3. Select a topic.
4. Observe: the sheet closes and the screen shows the source assigned to the new topic, but reloading the screen shows the original topic.

**Expected vs Actual**

- **Expected:** the save `Result` is checked; on failure the error is logged (`_logger.w`) and surfaced (SnackBar) and `_source` is left untouched.
- **Actual:** save failures are silent; the UI shows the reassignment as if it were saved.

## Code analysis
- `lib/features/ingestion/presentation/source_detail_screen.dart:220` — `await _sourceRepo.save(widget.sourceId, updated);` result discarded (no `try/catch`, no `isFailure` check).
- `lib/features/ingestion/presentation/source_detail_screen.dart:221` — `setState(() => _source = updated)` applied regardless of the write outcome.
- `lib/features/ingestion/presentation/source_detail_screen.dart:592-599` — topic-picker `ListTile.onTap` calls `_updateTopic(t.id)`.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
```dart
final saveResult = await _sourceRepo.save(widget.sourceId, updated);
if (saveResult.isFailure) {
  _logger.w('Failed to update topic for source ${widget.sourceId}', saveResult.error);
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
    );
  }
  return;
}
if (mounted) setState(() => _source = updated);
```
Add a widget test with a fake `SourceRepository` whose `save` returns `Result.failure`, asserting the source's topic is unchanged and an error SnackBar appears.
