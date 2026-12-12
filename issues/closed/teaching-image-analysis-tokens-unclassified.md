# Tutor image-analysis LLM call omits `feature` — tokens recorded as "unknown"

Status: claimed by sk-tokens-solidifier at 2026-10-17T10:18:14Z
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal to view actively running inferencing task and for what purpose."

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of tokens**, not live chat. Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category (extend `LlmTaskManager` / `LlmUsageMeter` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

## Closeness: FRAGILE

The token/task transparency subsystem exists end-to-end: `LlmUsageMeter`, `LlmTaskManager`, `LlmTaskType.fromFeature()`, and the `LlmTaskManagerScreen` task-type filter dropdown are all implemented. The live tutoring path at `conversation_manager.dart:293` correctly passes `feature: 'teaching'`, which maps to `LlmTaskType.tutor` via `fromFeature()`, so its tokens are visible under the `tutor` category.

However, the **tutor image-analysis sub-path** at `conversation_manager.dart:355-360` — invoked when a student submits an image for the tutor to interpret — calls `chatStream(...)` **without** the `feature` parameter. It defaults to `'general'` (`llm_chat_service.dart:564`), and `LlmTaskType.fromFeature('general')` returns `null` (`model_router.dart:89`), so all image-analysis tokens are recorded as `'unknown'` in `LlmUsageMeter.getTotalTokensPerTaskType()` (`llm_usage_meter.dart:193`). These tokens are invisible to the task-type filter dropdown and inflate the "unknown" catch-all, breaking the student's ability to see where tokens go for visual tutoring sessions.

The live teaching path was fixed in a prior pass; this specific call site was left behind.

## Severity

Major — Every image submitted to the tutor generates unattributed LLM spend. Image analysis is a core teaching modality (students upload diagrams, handwritten work, textbook pages), so the `'unknown'` bucket accumulates significant tokens that the student cannot see, steer, or budget. The "prep dominates live tokens" thesis cannot be verified because live tutoring tokens leak into `'unknown'`.

## Affected area

- `lib/features/teaching/services/conversation_manager.dart:355-360` — `chatStream` call omits `feature` parameter; defaults to `'general'`.
- `lib/features/teaching/services/conversation_manager.dart:293-301` — the live teaching path (for contrast) correctly passes `feature: 'teaching'`.
- `lib/core/services/llm/llm_chat_service.dart:557-565` — `chatStream` signature: `String feature = 'general'` default.
- `lib/core/services/llm/llm_chat_service.dart:701` — `_recordCompletion` uses `taskType: LlmTaskType.fromFeature(feature)?.name` → `null` for `'general'`.
- `lib/core/services/llm/model_router.dart:44-89` — `fromFeature('general')` returns `null` (no keyword match).
- `lib/core/services/llm_usage_meter.dart:189-196` — `getTotalTokensPerTaskType()` uses `record.taskType ?? 'unknown'` as the key, so image-analysis tokens pile up under `'unknown'`.

## Student impact

A student uploads a diagram or handwritten solution to the tutor for feedback. The tutor calls the LLM to interpret the image, generating usage that is recorded under `'unknown'` in the LLM Task Manager. Later, the student navigates to Settings → LLM Task Manager expecting to see breakdown by category. The `'unknown'` bucket is inflated, the `tutor` bucket under-counts live tutoring spend, and there is no way to see or cap visual-tutoring tokens.

## Steps to reproduce (real student journey)

1. Student opens a lesson and submits an image (e.g., a handwritten equation) to the tutor for explanation.
2. `ConversationManager` enters the image-analysis branch and calls `_llmService.chatStream(...)` at `conversation_manager.dart:355` **without** `feature`.
3. `chatStream` defaults `feature` to `'general'` (`llm_chat_service.dart:564`).
4. `_recordCompletion` (`llm_chat_service.dart:701`) records usage with `taskType: LlmTaskType.fromFeature('general')?.name` → `null`.
5. `LlmUsageMeter.getTotalTokensPerTaskType()` (`llm_usage_meter.dart:193`) groups this as `'unknown'`.
6. Student opens LLM Task Manager → token-per-task-type chart. Observe: no `tutor` attribution for the image-analysis call; `'unknown'` bucket is inflated.

## Expected per vision vs Actual

- **Expected:** The image-analysis `chatStream` call passes `feature: 'teaching_image_analysis'` (or similar), which contains `'teaching'` and maps to `LlmTaskType.tutor` via `fromFeature()`. Tokens appear under the `tutor` category in the task manager and live-token counters.
- **Actual:** `chatStream` is called without `feature` → defaults to `'general'` → `fromFeature('general')` returns `null` → tokens recorded as `'unknown'`.

## Code analysis

- `lib/features/teaching/services/conversation_manager.dart:355-360`:
  ```dart
  await for (final chunk in _llmService.chatStream(
    message: message,
    modelId: _modelId,
    memory: _memory,
    systemPrompt: l10n.tutorImageAnalysisSystemPrompt,
  )) {
  ```
  No `feature` parameter — defaults to `'general'`.

- `lib/features/teaching/services/conversation_manager.dart:293-301` (the fixed live-teaching path, for contrast):
  ```dart
  await for (final chunk in _llmService.chatStream(
    message: content,
    modelId: _modelId,
    memory: _memory,
    systemPrompt: '${entry.systemPrompt}\n\n${entry.userPrompt}',
    feature: 'teaching',  // ← correctly attributed
  )) {
  ```

- `lib/core/services/llm/llm_chat_service.dart:557-565`:
  ```dart
  Stream<String> chatStream({
    ...
    String feature = 'general',
  }) async* {
  ```

- `lib/core/services/llm/llm_chat_service.dart:695-702`:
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

A student submits an image to the tutor for analysis. The `LlmUsageMeter.getTotalTokensPerTaskType()` map includes a `tutor` key (not `'unknown'`) populated with the image-analysis tokens. In `LlmTaskManagerScreen`, the task-type filter shows `tutor` with the correct token count for the image-analysis call.

Concretely:
1. `conversation_manager.dart:355` — add `feature: 'teaching_image_analysis'` to the `chatStream` call (contains `'teaching'` → maps to `LlmTaskType.tutor` via `fromFeature`).
2. `test/features/teaching/services/conversation_manager_test.dart` — add a test asserting the image-analysis `chatStream` call passes `feature` containing `'teaching'` (mock `_llmService` and capture the argument).
3. `test/core/services/llm/model_router_test.dart` — assert `LlmTaskType.fromFeature('teaching_image_analysis')` returns `LlmTaskType.tutor`.
