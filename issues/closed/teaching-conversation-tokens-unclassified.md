# Teaching & mentor conversation LLM calls omit feature — tutor/mentor tokens recorded as "unknown" taskType

Status: claimed by sk-teaching-token at 2026-10-16T20:24:12Z
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of
> tokens**, not live chat. Students must be able to see and steer where
> tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category (extend `LlmTaskManager` /
> `LlmUsageMeter` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

## Closeness: DRIFTING

The token/task transparency subsystem exists end-to-end — `LlmUsageMeter`,
`LlmTaskManager`, `LlmTaskType.fromFeature()`, and the `LlmTaskManagerScreen`
task-type filter dropdown are all implemented. The `AgentLoop` was wired to pass
its `feature` parameter through (`agent_loop.dart:241`, `agent_loop.dart:205`)
and the four prep tools record correct `taskType` values when called directly
during mentor chat.

However, the **live conversation paths** — the two most frequent LLM callers in
the app — never pass a `feature` argument to `LlmService.chatStream`. Both
default to `String feature = 'general'` (`llm_chat_service.dart:403`), and
`LlmTaskType.fromFeature('general')` returns `null`. Consequently every live
tutoring and mentor turn is recorded with `taskType: null`, which the
`LlmUsageMeter` groups as `'unknown'` in `getTotalTokensPerTaskType()`
(`llm_usage_meter.dart:193`). The task-type filter dropdown in
`LlmTaskManagerScreen` only shows non-null types (`llm_task_manager_screen.dart:728`),
so tutor/mentor tasks are invisible to filtering and their tokens are hidden under
the catch-all `'unknown'` bucket. A third call site — conversation memory
compression — passes `feature: 'conversation_memory_compression'`
(`conversation_manager.dart:591`), but `fromFeature` has no case for it, so it too
falls to `'unknown'`.

We are getting closer (AgentLoop is fixed, the meter and portal exist), but the
primary student-facing LLM paths were never updated and continue to emit
unclassified usage.

## Severity

Major — live tutoring and mentor tokens, the largest category of daily LLM spend,
are silently unattributable. The student cannot distinguish "how many tokens did
my tutoring vs. mentoring vs. prep cost?" in the task-manager portal, the `hasTokenData`
gate (`llm_task_manager_screen.dart:99`) may read false for live-only sessions,
and the task-type filter cannot surface tutor/mentor tasks. The token-economy thesis
("students must be able to see and steer where tokens go") is broken at its most
visible surface.

## Affected area

- `lib/features/teaching/services/conversation_manager.dart:285-290` — calls
  `_llmService.chatStream(...)` with no `feature` parameter. Defaults to
  `'general'` → `fromFeature('general')` → `null` → `taskType` recorded as
  `'unknown'` instead of `'tutor'`.
- `lib/features/mentor/services/mentor_service.dart:232-237` — the non-agent
  fallback path (entered when `_agent` is null) calls `_llmService.chatStream(...)`
  with no `feature` parameter. Defaults to `'general'` → `null` → `'unknown'`
  instead of `'mentor'`. (The primary agent path at line 202 correctly passes
  `feature: 'mentor'`, but the fallback is dead to classification.)
- `lib/features/teaching/services/conversation_manager.dart:584-592` — calls
  `llmService.chat(...)` with `feature: 'conversation_memory_compression'`.
  `LlmTaskType.fromFeature('conversation_memory_compression')` returns `null`
  (no `'summar'` or `'compression'` keyword in the mapping), so memory-compression
  tokens are also recorded as `'unknown'`.
- `lib/core/services/llm/model_router.dart:44-81` — `fromFeature()` has cases for
  `tutor`/`teaching` and `mentor` but `'general'` (the default) and
  `'conversation_memory_compression'` are not handled.
- `lib/core/services/llm/llm_chat_service.dart:540` — `recordUsage` is called with
  `taskType: LlmTaskType.fromFeature(feature)?.name`, so `null` `taskType` is
  persisted as `'unknown'` by `getTotalTokensPerTaskType()`.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:99` —
  `hasTokenData = tasks.any((t) => t.tokensUsed > 0)` may be false when all tasks
  are agent-loop tasks (IdleExecutor still drops `tokensUsed`; see
  `idle-executor-completetask-no-tokens`); the screen falls back to the usage-meter
  totals instead.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:728` — task-type
  filter `.where((t) => t.taskType != null)` excludes `'unknown'` tasks from the
  dropdown, so unclassified live turns cannot even be selected.

## Student impact

A student opens Settings → LLM Task Manager to see "Tutor — 12K tokens this week"
and "Mentor — 8K tokens." Instead, the task-type filter shows only `background`
and `summarization`, and the token-per-task-type chart has a giant
`'unknown'` slice containing all live tutoring and mentor turns. They cannot
halve their tutoring spend or verify the "preparation dominates tokens" thesis
because the live-chat tokens are hidden in an unlabelled bucket. When all tasks
come from AgentLoop (no IdleExecutor tasks with `tokensUsed > 0`),
`hasTokenData` is false and the screen hides the token-usage panel entirely.

## Steps to reproduce (real student journey)

1. Student configures an API key and model in Settings.
2. Student starts a teaching lesson and exchanges several turns with the tutor
   (asks follow-up questions, requests clarification, submits answers).
3. Student closes the lesson and opens the mentor, asking "What are my weak
   topics?"
4. Student navigates to Settings → LLM Task Manager.
5. Observe: the task-type filter dropdown contains only the types that were
   explicitly passed a `feature` (e.g. `background`, `summarization`). No
   `tutor` or `mentor` entries appear. The token-per-task-type chart shows a
   large `'unknown'` category.
6. Inspect `LlmUsageMeter.getTotalTokensPerTaskType()`: the `'unknown'` key
   aggregates all live tutoring/mentor/turn tokens; `tutor` and `mentor` keys
   are absent or near-zero.

## Expected per vision vs Actual

- **Expected:** Every live tutoring turn records `taskType: 'tutor'`; every
  mentor turn records `taskType: 'mentor'`; memory-compression records
  `taskType: 'summarization'`. The task-type filter and token-per-category
  chart in `LlmTaskManagerScreen` show these explicitly so the student can see
  and steer where tokens go.
- **Actual:** `ConversationManager.sendMessage` and `MentorService.chat` (fallback
  path) call `chatStream` without `feature`, defaulting to `'general'` →
  `null` taskType → `'unknown'`. `conversation_manager.dart:591` passes
  `feature: 'conversation_memory_compression'` but `fromFeature` returns `null`.
  Live tutes and mentor turns are invisible in the per-task-type breakdown.

## Code analysis

- `lib/core/services/llm/llm_chat_service.dart:396-403` — `chatStream` signature:
  `String feature = 'general'` default; `_streamOpenRouter` (line 598-600) and
  `_streamOllama`/`_streamOpenAI` create the task with
  `taskType: LlmTaskType.fromFeature(feature)?.name`; `_recordCompletion`
  (line 540) records `taskType: LlmTaskType.fromFeature(feature)?.name`.
- `lib/core/services/llm/llm_chat_service.dart:328-335` — `chat` signature also
  has `String feature = 'general'` default; `_callOpenRouter` (line 556-558) and
  `_callOllama`/`_callOpenAI` likewise use `fromFeature`.
- `lib/core/services/llm/model_router.dart:44-81` — `fromFeature()`:
  - `f.contains('tutor') || f.contains('teaching')` → `LlmTaskType.tutor`
  - `f.contains('mentor')` → `LlmTaskType.mentor`
  - `'general'` → none of the above → `null`
  - `'conversation_memory_compression'` → none of the above → `null`
- `lib/features/teaching/services/conversation_manager.dart:285-290`:
  ```dart
  await for (final chunk in _llmService.chatStream(
    message: content,
    modelId: _modelId,
    memory: _memory,
    systemPrompt: '${entry.systemPrompt}\n\n${entry.userPrompt}',
  )) {
  ```
  No `feature:` argument.
- `lib/features/mentor/services/mentor_service.dart:232-237`:
  ```dart
  await for (final chunk in _llmService.chatStream(
    message: fullPrompt,
    modelId: _modelId,
    memory: _memory,
    systemPrompt: _mentorSystemPrompt(),
  )) {
  ```
  No `feature:` argument. (Contrast with the agent path at line 202-206 which
  correctly passes `feature: 'mentor'`.)
- `lib/features/teaching/services/conversation_manager.dart:584-592`:
  ```dart
  final result = await llmService.chat(
    ...
    feature: 'conversation_memory_compression',
  );
  ```
  `fromFeature('conversation_memory_compression')` → `null`.
- `lib/core/services/llm_usage_meter.dart:190-196` —
  `getTotalTokensPerTaskType()` uses `record.taskType ?? 'unknown'` as the key,
  so unclassified records pile up under `'unknown'`.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:99` —
  `hasTokenData = tasks.any((t) => t.tokensUsed > 0)`.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:728` —
  `.where((t) => t.taskType != null)` in the filter dropdown construction.

## Solidification criteria

A student finishes a teaching lesson and opens the mentor for a question, then
opens Settings → LLM Task Manager. The task-type filter dropdown includes
`tutor` and `mentor` entries, and the token-per-task-type chart shows
non-trivial totals under both. In `LlmUsageMeter.getTotalTokensPerTaskType()` the
`tutor` and `mentor` keys are populated with the live-turn tokens.

Concretely:
1. `conversation_manager.dart:285` passes `feature: 'teaching'` (or `'tutor'`)
   to `chatStream` so `fromFeature` returns `LlmTaskType.tutor`.
2. `mentor_service.dart:232` (fallback path) passes `feature: 'mentor'` to
   `chatStream` so `fromFeature` returns `LlmTaskType.mentor`.
3. `conversation_manager.dart:591` either renames its feature to
   `'summarization'` or `fromFeature` is extended to match
   `'conversation_memory_compression'` → `LlmTaskType.summarization`.
4. A unit test on `LlmUsageMeter` records usage with `feature: 'teaching'` and
   asserts `getTotalTokensPerTaskType()` has a `'tutor'` key with the expected
   token count and no `'unknown'` key for that record. A matching test covers
   `feature: 'mentor'`.
5. A widget test on `LlmTaskManagerScreen` seeded with `tutor` and `mentor`
   tasks shows those types in the filter dropdown and in the per-type token chart.
