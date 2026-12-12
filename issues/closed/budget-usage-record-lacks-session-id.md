# LlmUsageRecord and LlmTask lack sessionId/conversationId — token usage cannot be attributed to specific teaching sessions or lessons

Status: claimed by sk-solidifier at 2026-10-20T10:53:38Z
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task
> manager-like portal to view actively running inferencing task and for what
> purpose."

`docs/vision_next_term.md` §0 (Token principle):
> "preparation of courses must take the **majority of tokens**, not live chat.
> Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category (extend `LlmTaskManager` /
> `LlmUsageMeter` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

`docs/vision_next_term.md` §4.4 acceptance #1:
> "With budgets at defaults, a week of simulated off-periods shows prep tokens
> > live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

`agent_must_read.md` §89–96 (tracking):
> "The platform should track: study hours by subject, syllabus progress,
> performance history, **lesson completion**, practice behavior, weak/strong
> topic areas, adherence to planned study schedules."

## Closeness

DRIFTING — the token-transparency subsystem tracks usage by `feature`/`taskType`
and displays aggregates correctly in the `LlmTaskManagerScreen` task-type filter.
However, neither `LlmUsageRecord` nor `LlmTask` stores a `sessionId` or
`conversationId`, so every usage record or task can only be attributed to a
coarse category, never to the specific teaching lesson or session that consumed
it. The student can answer "how many tokens did prep spend in total this week?"
but cannot answer "how many tokens did my Organic Chemistry lesson on 2026-10-15
cost?" This blocks the §4.4 acceptance criterion from being drillable per
session and weakens the §0 thesis of student steerability.

## Severity

Medium — the aggregate token-economy counters (prep vs. live, per-category caps)
function correctly; the gap is the absence of per-session attribution, which
prevents drill-down and per-lesson cost visibility.

## Affected area

- `lib/core/services/llm_usage_meter.dart:7–32` — `LlmUsageRecord` model fields:
  `id, feature, modelId, inputTokens, outputTokens, cost, timestamp, success,
  taskType`. No `sessionId` or `conversationId` field.
- `lib/core/services/llm_usage_meter.dart:114–142` — `recordUsage()` signature
  accepts `id, feature, modelId, inputTokens, outputTokens, success, taskType`
  but no `sessionId`.
- `lib/core/services/llm_usage_meter.dart:36–46` — `toJson()` / `fromJson()`
  (lines 48–58) serialise every existing field but have no place for a session ID.
- `lib/core/services/llm_task_manager.dart:10–41` — `LlmTask` model fields:
  `id, feature, modelId, status, startTime, endTime, tokensUsed, estimatedCost,
  error, description, cancelCompleter, taskType`. No `sessionId` field.
- `lib/core/services/llm_task_manager.dart:171–192` — `createTask()` signature
  accepts `feature, modelId, description, taskType` but no `sessionId`.
- `lib/core/services/llm_task_manager.dart:43–55` — `toJson()` / `fromJson()`
  (lines 57–72) have no `sessionId` key.
- `lib/core/services/llm/llm_chat_service.dart:698–721` — `_recordCompletion()`
  calls `_usageMeter?.recordUsage(...)` without passing a session context.
- `lib/core/services/llm/llm_chat_service.dart:114–136` — `recordUsage()` in
  `_recordCompletion` does not thread a session ID.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:163–165` —
  `_filteredTasks()` filters by `taskType` only; there is no session-level filter
  dropdown or selector.
- `lib/core/data/models/session_model.dart:11,20` — `TutorMetadata.totalTokensUsed`
  is stored per-session but computed independently via chars/4 estimation
  (see companion issue `teaching-session-tokens-estimated-not-actual`).

## Description

The `LlmUsageRecord` and `LlmTask` data models were designed to classify usage
by `taskType` (tutor, mentor, background, generation, …) so the student can see
spend per category. That classification is now functioning correctly after the
closed issues `teaching-conversation-tokens-unclassified.md` and
`ingestion-syllabus-topic-extraction-tokens-unclassified.md`.

However, neither model carries a `sessionId` or `conversationId`. The
`LlmUsageMeter.recordUsage()` method (llm_usage_meter.dart:114) and the
`LlmTaskManager.createTask()` method (llm_task_manager.dart:171) both lack a
`sessionId` parameter. The `_recordCompletion` method in `LlmChatService`
(llm_chat_service.dart:698) calls `recordUsage` without any session context.
The `LlmTaskManagerScreen` filter (llm_task_manager_screen.dart:163) only
filters by `taskType`.

This means every token-usage record is anonymous with respect to which lesson
or tutoring session triggered it. There is no API-level join key between a
`TutorSession` (tutor_session_model.dart) / `Session` (session_model.dart) and
its `LlmUsageRecord`s or `LlmTask`s.

## Student impact

A student opens Settings → LLM Task Manager and sees:

- "Prep — 45K tokens" and "Live — 12K tokens" (correct at the category level).
- They cannot click into "tutor" and see "Organic Chemistry lesson on Oct 15
  cost 3.2K tokens" — every tutor turn is lumped into a single `tutor` bucket
  with no per-session breakdown.
- The per-session `totalTokensUsed` shown in Session History and the Dashboard
  (session_model.dart:11, tutor_session_model.dart:55) is computed via a
  crude `chars/4` heuristic, so even the per-session number they *do* see is
  inaccurate (see companion issue
  `teaching-session-tokens-estimated-not-actual`).
- The §0 thesis test ("prep dominates live tokens") can only be verified at
  the aggregate level, not per session, so a student cannot spot-check whether
  a single expensive lesson unexpectedly consumed a large fraction of their
  live-token budget.

## Steps to reproduce (real student journey)

1. Student configures an API key and a tutor model in Settings.
2. Student schedules and attends a 45-minute tutoring lesson on "Newton's Laws"
   (session ID `sess_newton_001`).
3. During the lesson, the tutor generates a lesson plan, exchanges 8 turns,
   performs image analysis on a submitted diagram, and produces a post-lesson
   summary — all via `LlmService.chatStream` / `chat`.
4. Student opens Settings → LLM Task Manager → filters by `tutor`.
5. Observe: all tutor-turn records appear under a single `tutor` bucket. There
   is no way to select "Newton's Laws lesson" and see only that lesson's token
   spend.
6. Inspect `LlmUsageMeter.getRecords()`: every record has `feature: 'teaching'`,
   `taskType: 'tutor'`, but no `sessionId` field exists to match records to
   `sess_newton_001`.

## Expected per vision vs Actual

- **Expected:** Every `LlmUsageRecord` and `LlmTask` carries a `sessionId`
  (or `conversationId`) that links it to the `TutorSession` / `Session` that
  triggered the LLM call. The `LlmTaskManagerScreen` can filter records and
  tasks by session, showing per-lesson token counts and costs.
- **Actual:** `LlmUsageRecord` (llm_usage_meter.dart:7–32) and `LlmTask`
  (llm_task_manager.dart:10–41) have no `sessionId`/`conversationId` field;
  `recordUsage()` and `createTask()` don't accept one; `_recordCompletion`
  (llm_chat_service.dart:698) doesn't pass one; the screen filter
  (llm_task_manager_screen.dart:163) only filters by `taskType`.

## Code analysis

```
lib/core/services/llm_usage_meter.dart:7-32
  class LlmUsageRecord {
    final String id;          // ← task-level id, not session-level
    final String feature;     // e.g. 'teaching'
    final String modelId;
    final int inputTokens;
    final int outputTokens;
    final double cost;
    final DateTime timestamp;
    final bool success;
    final String? taskType;   // e.g. 'tutor'
    // NO sessionId / conversationId field
  }

lib/core/services/llm_usage_meter.dart:114-142
  LlmUsageRecord recordUsage({
    required String id,
    required String feature,
    required String modelId,
    required int inputTokens,
    required int outputTokens,
    bool success = true,
    String? taskType,
    // NO sessionId parameter
  })

lib/core/services/llm_task_manager.dart:10-41
  class LlmTask {
    ...
    final String? taskType;
    // NO sessionId field
  }

lib/core/services/llm_task_manager.dart:171-192
  String createTask({
    required String feature,
    required String modelId,
    String? description,
    String? taskType,
    // NO sessionId parameter
  })

lib/core/services/llm/llm_chat_service.dart:698-721
  void _recordCompletion({
    required String taskId,
    required String feature,
    required String modelId,
    required int inputTokens,
    required int outputTokens,
    int? tokensUsed,
    String? taskType,
  }) {
    ...
    _usageMeter?.recordUsage(
      id: taskId.isNotEmpty ? taskId : 'usage_${...}',
      feature: feature,
      modelId: modelId,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name,
      // session context is NOT available here
    );
  }

lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:163-165
  List<LlmTask> _filteredTasks(List<LlmTask> tasks) {
    if (_selectedTaskType == null) return tasks;
    return tasks.where((t) => t.taskType == _selectedTaskType).toList();
    // No session-level filter
  }
```

## Solidification criteria

A student completes a tutoring lesson (session `sess_newton_001`), then opens
Settings → LLM Task Manager. The task-type filter dropdown includes a
`sessionId` selector (or per-task session pill). Clicking "tutor" shows a
list of tutor tasks, each annotated with its session ID; selecting
`sess_newton_001` filters the list to only that lesson's token spend.
`LlmUsageMeter.getRecords()` returns records that have a non-null
`sessionId` field matching the `TutorSession.id`, and
`getRecordsBySession(sessionId)` returns exactly the records for that lesson.
A unit test on `LlmUsageMeter` records usage with a `sessionId` and asserts
`getRecords()` returns a record whose `sessionId` matches.

Concretely: add `String? sessionId` to `LlmUsageRecord` and `LlmTask`, thread
it through `recordUsage()` / `createTask()`, pass the active session ID from
`ConversationManager.sessionId` (conversation_manager.dart:124) and
`TutorSession.id` (tutor_session_model.dart:7) into the `chatStream` / `chat`
calls (and `AgentLoop.runStream` feature path), and add a session filter to
`LlmTaskManagerScreen`.
