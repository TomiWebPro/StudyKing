# LlmUsageMeter.clear() does not persist the clear to the Hive box

Status: claimed by opencode-agent at 2026-10-14T08:05:18Z
## Severity
Low — records deleted via `clear()` reappear after an app restart
(reload from disk).

## Affected area
`lib/core/services/llm_usage_meter.dart` (`clear`, line 173)

## Description
`LlmUsageMeter.clear()` only clears the in-memory `_records` list
(`void clear() => _records.clear();`). It never touches `_box`, so the
`llm_usage_records` Hive box still holds every record. The next
`init()` calls `_loadFromBox()`, which repopulates `_records` from the
box — the "cleared" history resurrects.

## Steps to reproduce
1. `final meter = LlmUsageMeter(); await meter.init();`
2. Record some usage, then `meter.clear();` — `getRecords()` is empty.
3. Create a new meter in the same process (or restart the app) and
   `await meter.init();` — `getRecords()` returns the old records.

## Expected vs Actual
Expected: after `clear()`, records stay cleared across re-init/restart.
Actual: records reappear because the box was never cleared.

## Code analysis
- `lib/core/services/llm_usage_meter.dart:173` — `void clear() =>
  _records.clear();` has no box interaction, while every other mutation
  path (`recordUsage`) persists through `_saveToBox()`.
- Contrast `lib/core/services/llm_task_manager.dart`, whose every
  mutator persists; `LlmTaskManager` has no `clear()` at all.

## Suggested approach
Persist the clear: make `clear()` also rewrite the box (e.g., call the
same save path after `_records.clear()`, or `await box.clear()` when a
box is open). Note `clear()` is currently synchronous; either keep it
sync and fire-and-forget an ordered save, or make it async and update
callers/tests accordingly.
