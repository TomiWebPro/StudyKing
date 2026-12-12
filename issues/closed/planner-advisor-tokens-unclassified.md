# Planner advisor LLM calls are unclassified — plan-generation/adaptation tokens recorded as "unknown"

Status: claimed by sk-vision-solidifier at 2026-10-17T20:25:51Z
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal to view actively running inferencing task and for what purpose."

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of tokens**, not live chat. Students must be able to see and steer where tokens go."

`agent_must_read.md` §54–67 (Assistance / Mentor Mode — planning):
> "This assistant should help with: planning long-term study goals, creating or modifying study roadmaps, adjusting study pacing."

`docs/vision_next_term.md` §4.1:
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue): … Mastery/plan refresh (weak-topic analysis, readiness scoring, roadmap adjustment proposals …)."

## Closeness: DRIFTING

The token/task transparency subsystem is implemented and `LlmTaskType.fromFeature()` correctly classifies all live-teaching (`teaching`), mentor (`mentor`), ingestion (`content_classification`, `question_generation`, `content_summarization`, `question_variants`, `pdf_ingestion`, etc.), and memory-compression (`conversation_memory_compression`) feature strings. The `IdleExecutor` bridges aggregate prep spend to the `LlmUsageMeter` for pipeline tasks.

However, the **planner advisor** (`LlmPlannerAdvisorStrategy`) passes `feature: 'planner_advisor_$feature'` (where `$feature` is `'plan_generation'` or `'plan_adaptation'`) to `LlmService.chat()` at `llm_planner_advisor_strategy.dart:162`. Neither `'planner_advisor_plan_generation'` nor `'planner_advisor_plan_adaptation'` matches any keyword branch in `fromFeature()` (`model_router.dart:44-89`): they do not contain `transcription`, `ocr`, `classif`, `topic_extraction`, `question_generation`, `variant_generation`, `summar`, `evaluation`, `mentor`, `tutor`, `teaching`, `background`, `idle`, `pdf_ingestion`, `question_variants`, `lesson_prep`, `embeddings`, or `mastery_refresh`. `fromFeature()` returns `null` for both.

`llm_chat_service.dart:701` then records `taskType: null` on the `LlmUsageRecord`, and `llm_usage_meter.dart:193` groups it under `'unknown'` in `getTotalTokensPerTaskType()`. The tokens are recorded (not silently dropped) but are invisible to the task-type filter dropdown and the token-per-category breakdown. We are getting closer on token transparency (all other features classify correctly), but planner advisory spend continues to leak into the `'unknown'` catch-all.

## Severity

Medium — Plan generation/adaptation is a core planning capability invoked whenever a student creates or adapts a study roadmap (e.g., "I want to learn Organic Chemistry in 180 days"). The advisor LLM call is token-bearing (it analyzes mastery, adherence, and syllabus data to produce a structured recommendation). Its tokens are hidden under `'unknown'`, so the student cannot see how much plan-generation costs, and the prep-vs-live ratio is skewed because these tokens are counted as non-attributable rather than as mentor/planning work. While smaller in scope than the bulk-ingestion attribution gap (`prep-pipeline-internal-llm-calls-unattributed`), it affects every plan-generation journey.

## Affected area

- `lib/features/planner/services/llm_planner_advisor_strategy.dart:154-162` — `_callAndParse()` passes `feature: 'planner_advisor_$feature'` to `LlmService.chat()`; the actual feature strings are `'planner_advisor_plan_generation'` (passed from `personal_learning_plan_service.dart:269`) and `'planner_advisor_plan_adaptation'` (from `llm_planner_advisor_strategy.dart:61`, defined but not yet called in production).
- `lib/core/services/llm/model_router.dart:44-89` — `LlmTaskType.fromFeature()` has no branch matching `planner_advisor_*` strings; returns `null`.
- `lib/core/services/llm/llm_chat_service.dart:701` — `_recordCompletion()` calls `_usageMeter?.recordUsage(..., taskType: LlmTaskType.fromFeature(feature)?.name)` → `null` for planner-advisor features.
- `lib/core/services/llm/llm_chat_service.dart:719, 761` — `createTask()` likewise passes `taskType: LlmTaskType.fromFeature(feature)?.name` → `null`, so the `LlmTask` on `LlmTaskManager` is invisible to the task-type filter.
- `lib/core/services/llm_usage_meter.dart:190-196` — `getTotalTokensPerTaskType()` uses `record.taskType ?? 'unknown'` as the bucket key.
- `test/core/services/llm/model_router_test.dart:145-210` — `fromFeature` tests cover `mentor`, `tutor`, `teaching`, `summarization`, etc., but have no assertion for `planner_advisor_*` features.

## Student impact

A student says to the mentor: "I want to learn IB Biology in 180 days." The mentor agent calls `CreatePlanTool`, which invokes `PlannerService.generatePlan()` → `PersonalLearningPlanService._buildPlan()` → `LlmPlannerAdvisorStrategy.analyzeForPlanGeneration()` → `_llmService.chat(feature: 'planner_advisor_plan_generation')`. The LLM call performs mastery analysis, adherence review, and syllabus parsing to produce a structured plan recommendation. All tokens consumed by this call are recorded on the `LlmUsageMeter` with `taskType: null`, appearing under the generic `'unknown'` bucket in Settings → LLM Task Manager → token-per-task-type chart.

The student cannot distinguish plan-generation spend from other unclassified usage, cannot verify the "prep dominates live tokens" thesis for planning work, and cannot see or steer how many tokens the planner advisor consumed. If future plan-adaptation journeys use `analyzeForAdaptation` (`'planner_advisor_plan_adaptation'`), those tokens will also leak into `'unknown'`.

## Steps to reproduce (real student journey)

1. Student opens the mentor chat and says: "Create a 180-day plan for IB Biology."
2. The mentor agent invokes `CreatePlanTool` (`create_plan_tool.dart:47`), which calls `PlannerService.generatePlan()`.
3. `PersonalLearningPlanService._buildPlan()` calls `advisor.analyzeForPlanGeneration(...)` (`personal_learning_plan_service.dart:269`).
4. `LlmPlannerAdvisorStrategy._callAndParse()` calls `_llmService.chat(feature: 'planner_advisor_plan_generation')` (`llm_planner_advisor_strategy.dart:162`).
5. `LlmService.chat()` creates an `LlmTask` with `taskType: LlmTaskType.fromFeature('planner_advisor_plan_generation')?.name` → `null` (`llm_chat_service.dart:719`).
6. After the LLM responds, `_recordCompletion()` calls `_usageMeter?.recordUsage(taskType: LlmTaskType.fromFeature('planner_advisor_plan_generation')?.name)` → `null` (`llm_chat_service.dart:701`).
7. `LlmUsageMeter.getTotalTokensPerTaskType()` groups this record under `'unknown'` (`llm_usage_meter.dart:193`).
8. Student opens Settings → LLM Task Manager → token-per-task-type chart. Observe: the `'unknown'` bucket is inflated; there is no `mentor` or `background` attribution for plan-generation spend.

## Expected per vision vs Actual

- **Expected:** The planner advisor's `feature: 'planner_advisor_$feature'` strings are classified by `LlmTaskType.fromFeature()` as a recognized task type (e.g., `LlmTaskType.mentor`, since planning is an Assistance/Mentor Mode capability per `agent_must_read.md` §54–67), so planner advisory tokens are visible under a named category in the task-type breakdown and the live-vs-prep ratio.
- **Actual:** `fromFeature('planner_advisor_plan_generation')` and `fromFeature('planner_advisor_plan_adaptation')` both return `null` → `taskType` is `null` → tokens are bucketed as `'unknown'` alongside any other unclassified calls.

## Code analysis (file:line)

- `lib/features/planner/services/llm_planner_advisor_strategy.dart:154-164`:
  ```dart
  Future<Result<AdvisorAnalysis>> _callAndParse(
    String prompt,
    String feature,   // 'plan_generation' or 'plan_adaptation'
  ) async {
    try {
      final result = await _llmService.chat(
        message: prompt,
        modelId: _modelId,
        feature: 'planner_advisor_$feature',  // ← 'planner_advisor_plan_generation',
        localeName: _localeName,              //   'planner_advisor_plan_adaptation'
      );
  ```
- `lib/features/planner/services/personal_learning_plan_service.dart:269`:
  ```dart
  final analysisResult = await advisor.analyzeForPlanGeneration(
    ...
  );
  ```
  This is the active production call site; `'plan_generation'` is passed as the inner feature name.
- `lib/features/planner/services/llm_planner_advisor_strategy.dart:61`:
  ```dart
  return _callAndParse(prompt, 'plan_adaptation');
  ```
  `analyzeForAdaptation()` exists and passes `'plan_adaptation'`, but is currently not invoked from any production code path.
- `lib/core/services/llm/model_router.dart:44-89` — `fromFeature()` keyword chain: no `case`/branch contains `'planner_advisor'`; execution falls through to `return null` at line 89.
- `lib/core/services/llm/llm_chat_service.dart:701`:
  ```dart
  _usageMeter?.recordUsage(
    ...
    taskType: LlmTaskType.fromFeature(feature)?.name,  // ← null for planner_advisor_*
  );
  ```
- `lib/core/services/llm/llm_chat_service.dart:719, 761`:
  ```dart
  final taskId = _taskManager?.createTask(
    feature: feature,
    modelId: modelId,
    taskType: LlmTaskType.fromFeature(feature)?.name,  // ← null for planner_advisor_*
  ) ?? '';
  ```
- `lib/core/services/llm_usage_meter.dart:190-196`:
  ```dart
  Map<String, int> getTotalTokensPerTaskType() {
    final totals = <String, int>{};
    for (final record in _records) {
      final key = record.taskType ?? 'unknown';  // ← planner advisor tokens pile up here
      totals[key] = (totals[key] ?? 0) + record.totalTokens;
    }
    return totals;
  ```

## Solidification criteria

A student creates a 180-day study plan via the mentor agent. `LlmUsageMeter.getTotalTokensPerTaskType()` includes a named key (e.g., `mentor`) populated with the plan-generation tokens, and there is no `'unknown'` entry for that record. In `LlmTaskManagerScreen`, the task-type filter dropdown shows the classified category with the planner advisory spend.

Concretely:
1. `lib/core/services/llm/model_router.dart:72` — add `f.contains('planner_advisor')` to the `mentor` classification branch (or to a dedicated `background` branch if planning analysis is to be counted as prep; the primary intent is that tokens must not fall into `'unknown'`). Recommended: map to `LlmTaskType.mentor` since planning is an Assistance/Mentor Mode capability (`agent_must_read.md` §54–67) and the planner advisor is invoked from mentor agent tools (`CreatePlanTool`).
2. `test/core/services/llm/model_router_test.dart:145-210` — add assertions:
   ```dart
   expect(LlmTaskType.fromFeature('planner_advisor_plan_generation'), equals(LlmTaskType.mentor));
   expect(LlmTaskType.fromFeature('planner_advisor_plan_adaptation'), equals(LlmTaskType.mentor));
   ```
3. `test/core/services/llm_usage_meter_test.dart` — add a test recording usage with `feature: 'planner_advisor_plan_generation'` and assert `getTotalTokensPerTaskType()` has a `'mentor'` key with the expected token count and no `'unknown'` key for that record (mirroring the existing teaching/mentor test).
4. Verify the fallback path (`llm_chat_service.dart:471`, `feature: '$feature (fallback)'`) — `'planner_advisor_plan_generation (fallback)'` must also classify correctly after the fix.
