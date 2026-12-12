# Quick Guide chatStream omits `feature` — tokens recorded as "unknown"

Status: claimed by vision-agent at 2026-10-18T02:26:29Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal to view actively running inferencing task and for what purpose."

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of tokens**, not live chat. Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category (extend `LlmTaskManager` / `LlmUsageMeter` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

## Closeness: DRIFTING

The token/task transparency subsystem is implemented and the live-teaching path (`conversation_manager.dart:293`, `feature: 'teaching'`) and mentor path (`mentor_service.dart:239`, `feature: 'mentor'`) both correctly classify their LLM calls. `LlmTaskType.fromFeature()` covers these and the §4.1 prep features.

However, the **Quick Guide screen** at `quick_guide_screen.dart:171-176` calls `_llmService.chatStream(...)` **without** the `feature` parameter. It defaults to `'general'` (`llm_chat_service.dart:564`), and `LlmTaskType.fromFeature('general')` returns `null` (`model_router.dart:89`), so all quick-guide LLM tokens are recorded as `'unknown'` in `LlmUsageMeter.getTotalTokensPerTaskType()` (`llm_usage_meter.dart:193`). These tokens are invisible to the task-type filter dropdown and inflate the `'unknown'` catch-all.

## Severity

Medium — The Quick Guide is a teaching aid (just-in-time reference during a lesson), so its LLM calls are "live teaching" spend that should be attributable under `tutor`. Without classification, these tokens leak into `'unknown'`, distorting the live-vs-prep token ratio that the student uses to steer their budget. The impact is smaller than full tutoring, but the principle ("students must see where tokens go") is violated.

## Affected area

- `lib/features/quickguide/presentation/quick_guide_screen.dart:171-176` — `chatStream` call omits `feature` parameter; defaults to `'general'`.
- `lib/core/services/llm/llm_chat_service.dart:557-565` — `chatStream` signature: `String feature = 'general'` default.
- `lib/core/services/llm/llm_chat_service.dart:701` — `_recordCompletion` uses `taskType: LlmTaskType.fromFeature(feature)?.name` → `null` for `'general'`.
- `lib/core/services/llm/llm_chat_service.dart:719,761,852,868,899,988,1029` — all `createTask` calls likewise pass `taskType: LlmTaskType.fromFeature(feature)?.name` → `null`.
- `lib/core/services/llm/model_router.dart:44-89` — `fromFeature('general')` returns `null` (no keyword match).
- `lib/core/services/llm_usage_meter.dart:189-196` — `getTotalTokensPerTaskType()` uses `record.taskType ?? 'unknown'` as the key.

## Student impact

A student opens the Quick Guide during a lesson to get a just-in-time explanation of a concept. The guide calls the LLM to generate a tailored explanation, but these tokens are recorded under `'unknown'` in the LLM Task Manager. The student cannot see how much live teaching spend is going to the Quick Guide, and the `'unknown'` bucket grows with each use.

## Steps to reproduce (real student journey)

1. Student opens a lesson and taps the Quick Guide button for a just-in-time explanation.
2. `QuickGuideScreen` calls `llm.chatStream(...)` at `quick_guide_screen.dart:171` **without** `feature`.
3. `chatStream` defaults `feature` to `'general'` (`llm_chat_service.dart:564`).
4. `_recordCompletion` (`llm_chat_service.dart:701`) records usage with `taskType: LlmTaskType.fromFeature('general')?.name` → `null`.
5. `createTask` calls (`llm_chat_service.dart:719`, etc.) likewise record `taskType: null`.
6. `LlmUsageMeter.getTotalTokensPerTaskType()` (`llm_usage_meter.dart:193`) groups this as `'unknown'`.
7. Student opens LLM Task Manager → token-per-task-type chart. Observe: `'unknown'` bucket is inflated; no `tutor` attribution for quick-guide calls.

## Expected per vision vs Actual

- **Expected:** The quick-guide `chatStream` call passes `feature: 'tutor_quick_guide'` (or similar), which contains `'tutor'` and maps to `LlmTaskType.tutor` via `fromFeature()`. Tokens appear under the `tutor` category in the task manager and live-token counters.
- **Actual:** `chatStream` is called without `feature` → defaults to `'general'` → `fromFeature('general')` returns `null` → tokens recorded as `'unknown'`.

## Code analysis

- `lib/features/quickguide/presentation/quick_guide_screen.dart:171-176`:
  ```dart
  await for (final chunk in llm.chatStream(
    message: text,
    modelId: effectiveModelId,
    memory: _getMemory(),
    systemPrompt: effectiveSystem,
  )) {
  ```
  No `feature` parameter — defaults to `'general'`.

- `lib/core/services/llm/llm_chat_service.dart:557-565`:
  ```dart
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
  }) async* {
  ```

- `lib/core/services/llm/llm_chat_service.dart:701`:
  ```dart
  _usageMeter?.recordUsage(
    ...
    feature: feature,
    taskType: LlmTaskType.fromFeature(feature)?.name,  // null for 'general'
  );
  ```

- `lib/core/services/llm/model_router.dart:44-89` — `fromFeature()`: no case matches `'general'`; returns `null` at line 89.

- `lib/core/services/llm_usage_meter.dart:189-196`:
  ```dart
  final key = record.taskType ?? 'unknown';
  totals[key] = (totals[key] ?? 0) + record.totalTokens;
  ```

## Solidification criteria

A student opens the Quick Guide during a lesson and receives an LLM-generated explanation. The `LlmUsageMeter.getTotalTokensPerTaskType()` map includes a `tutor` key (not `'unknown'`) populated with the quick-guide tokens. In `LlmTaskManagerScreen`, the task-type filter shows `tutor` with the correct token count.

Concretely:
1. `quick_guide_screen.dart:171` — add `feature: 'tutor_quick_guide'` to the `chatStream` call (contains `'tutor'` → maps to `LlmTaskType.tutor` via `fromFeature`).
2. `test/features/quickguide/presentation/quick_guide_screen_test.dart` — add a test asserting the `chatStream` call passes `feature` containing `'tutor'` (mock `llm` and capture the argument).
3. `test/core/services/llm/model_router_test.dart` — assert `LlmTaskType.fromFeature('tutor_quick_guide')` returns `LlmTaskType.tutor`.
