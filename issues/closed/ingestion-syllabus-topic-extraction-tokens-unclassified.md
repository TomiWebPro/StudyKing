# Syllabus topic-extraction LLM calls are unclassified — ingestion tokens recorded as "unknown"
Status: claimed by sk-vision at 2026-10-16T22:04:21Z
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal to view actively running inferencing task and for what purpose."

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of tokens**, not live chat. Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue):
> PDF/textbook parsing → knowledge base (chunk → embed → link to topics/syllabi)."

## Closeness: DRIFTING

The token/task transparency subsystem exists end-to-end — `LlmUsageMeter`, `LlmTaskManager`, `LlmTaskType.fromFeature()`, and the `LlmTaskManagerScreen` task-type filter dropdown are all implemented. The live tutoring path (`conversation_manager.dart:293`, `feature: 'teaching'`) and the mentor path (`mentor_service.dart:239`, `feature: 'mentor'`) were both fixed in the recently-closed `teaching-conversation-tokens-unclassified.md`. The `fromFeature()` mapping was also extended to cover the §4.1 prep features (`pdf_ingestion`, `question_variants`, `lesson_prep`, `embeddings`, `mastery_refresh` → `background`; `conversation_memory_compression` → `summarization`).

However, the **ingestion pipeline's syllabus-topic-extraction step** — which parses entire syllabi to build topic lists — still passes `feature: 'syllabus_topic_extraction'` (`content_pipeline.dart:807`), and `LlmTaskType.fromFeature()` has **no case** for this string (no keyword match for `'classif'`, `'summar'`, `'generation'`, `'background'`, etc.). `fromFeature('syllabus_topic_extraction')` returns `null`, which `llm_chat_service.dart:540` records as `taskType: null`, which `llm_usage_meter.dart:193` groups as `'unknown'` in `getTotalTokensPerTaskType()`. Because this is a high-volume ingestion operation (every syllabus upload triggers it), prep-token attribution is silently polluted the `'unknown'` catch-all.

We are getting closer (the live teaching and mentor paths are solid), but one ingestion call site was left behind and continues to emit unclassified usage that breaks token attribution for syllabus processing.

## Severity

Medium — Syllabus topic extraction is a routine, potentially token-heavy ingestion operation (parsing full syllabi), but its spend is invisible under the `'unknown'` bucket in the task-manager portal. Students cannot see or steer syllabus-processing spend, and the `PrepBudgetService.spendingByCategory()` / token-per-category chart cannot attribute ingestion costs. The token-economy thesis ("students must be able to see and steer where tokens go") is partially broken for one of the most common off-period ingestion paths.

## Affected area

- `lib/features/ingestion/services/content_pipeline.dart:793-808` — `_extractTopicsFromSyllabus()` calls `_llmService.chat(...)` with `feature: 'syllabus_topic_extraction'` but no classification path exists. Note the method already receives `classificationModelId` (line 796), confirming this is conceptually a classification/extraction task.
- `lib/core/services/llm/model_router.dart:44-83` — `LlmTaskType.fromFeature()` checks for `'classif'`, `'summar'`, `'generation'`, `'background'`, and other keywords, but none match `'syllabus_topic_extraction'`. Returns `null`.
- `lib/core/services/llm/llm_chat_service.dart:534-541` — `_recordCompletion` calls `_usageMeter?.recordUsage(..., taskType: LlmTaskType.fromFeature(feature)?.name)`. With `feature='syllabus_topic_extraction'`, `taskType` is `null`.
- `lib/core/services/llm/llm_chat_service.dart:558,600,691,738,827,868` — `createTask` calls likewise pass `taskType: LlmTaskType.fromFeature(feature)?.name` → `null` → task is invisible to the task-type filter.
- `lib/core/services/llm_usage_meter.dart:189-196` — `getTotalTokensPerTaskType()` uses `record.taskType ?? 'unknown'` as the key, so syllabus-extraction tokens pile up under `'unknown'`.
- `lib/core/services/llm/model_router.dart:10-16` — `LlmTaskType` enum has no dedicated `extraction` variant; the closest semantic fit is `classification` (the method already uses `classificationModelId`).

## Student impact

A student uploads a syllabus for a new course (e.g., "Learn IB Biology in 180 days"). The `ContentPipeline._extractTopicsFromSyllabus()` runs an LLM call to parse topic names from the syllabus text. Later, the student opens Settings → LLM Task Manager expecting to see breakdown by category. Instead, all syllabus-extraction tokens are hidden under a bloated `'unknown'` bucket alongside any other unclassified calls. The student cannot see how many tokens syllabus parsing consumed, cannot set or adjust a budget for it, and the "preparation dominates tokens" thesis cannot be verified because ingestion spend leaks into `'unknown'`.

## Steps to reproduce (real student journey)

1. Student opens the app, creates a new subject, and uploads a syllabus PDF.
2. `ContentPipeline.processContent()` calls `_extractTopicsFromSyllabus()` (`content_pipeline.dart:793`), which invokes `_llmService.chat()` with `feature: 'syllabus_topic_extraction'` (`content_pipeline.dart:807`).
3. `llm_chat_service.dart:540` records usage with `taskType: LlmTaskType.fromFeature('syllabus_topic_extraction')?.name` → `null`.
4. Student navigates to Settings → LLM Task Manager → token-per-task-type chart.
5. Observe: the `'unknown'` bucket contains the syllabus-extraction tokens; there is no `'classification'` entry for ingestion extraction work.
6. Inspect `LlmUsageMeter.getTotalTokensPerTaskType()`: the `'classification'` key is absent (or near-zero), while `'unknown'` is inflated.

## Expected per vision vs Actual

- **Expected:** Every `syllabus_topic_extraction` call records `taskType: 'classification'` (since the pipeline already uses `classificationModelId` and extraction is a content-classification operation). The token-per-task-type chart and filter dropdown in `LlmTaskManagerScreen` show `'classification'` with the syllabus-parsing spend attributable.
- **Actual:** `fromFeature('syllabus_topic_extraction')` returns `null` → `taskType` is `null` → tokens are recorded under `'unknown'` alongside any other unclassified calls. No `'classification'` attribution for ingestion extraction.

## Code analysis

- `lib/features/ingestion/services/content_pipeline.dart:793-808`:
  ```dart
  Future<List<String>> _extractTopicsFromSyllabus(
    String content,
    String subjectId,
    String classificationModelId,   // ← uses classification model
  ) async {
    ...
    final result = await _llmService.chat(
      message: prompt,
      modelId: classificationModelId,
      systemPrompt: 'You are a syllabus parser. ...',
      feature: 'syllabus_topic_extraction',  // ← line 807, unclassified
    );
  ```
- `lib/core/services/llm/model_router.dart:44-83` — `fromFeature()`:
  - `'classif'` → `LlmTaskType.classification` (but `'syllabus_topic_extraction'` does not contain `'classif'`)
  - No case matches `'syllabus_topic_extraction'` → returns `null`
- `lib/core/services/llm/llm_chat_service.dart:534-541`:
  ```dart
  _usageMeter?.recordUsage(
    ...
    taskType: LlmTaskType.fromFeature(feature)?.name,  // ← null for syllabus_topic_extraction
  );
  ```
- `lib/core/services/llm_usage_meter.dart:189-196`:
  ```dart
  final key = record.taskType ?? 'unknown';
  totals[key] = (totals[key] ?? 0) + record.totalTokens;  // ← piles up under 'unknown'
  ```

## Solidification criteria

A student uploads a syllabus. The `LlmUsageMeter.getTotalTokensPerTaskType()` map includes a `'classification'` key populated with the syllabus-extraction tokens, and there is no `'unknown'` entry for that record. In `LlmTaskManagerScreen`, the task-type filter dropdown includes `'classification'` and the token-per-category chart shows the ingestion extraction spend.

Concretely:
1. `model_router.dart:44-83` — extend `fromFeature()` to map `'syllabus_topic_extraction'` → `LlmTaskType.classification` (add `f.contains('syllabus_topic_extraction')` to the classification branch, or more robustly `f.contains('topic_extraction')`).
2. `test/core/services/llm/model_router_test.dart:145-197` — add an assertion: `expect(LlmTaskType.fromFeature('syllabus_topic_extraction'), equals(LlmTaskType.classification))`.
3. `test/core/services/llm_usage_meter_test.dart` — add a test recording usage with `feature: 'syllabus_topic_extraction'` and assert `getTotalTokensPerTaskType()` has a `'classification'` key with the expected token count and no `'unknown'` key for that record (mirroring the existing `teaching`/`mentor` test at lines 225–264).
