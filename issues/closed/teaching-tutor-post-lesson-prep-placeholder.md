# TutorService post-lesson prep creates placeholder lessons instead of invoking PreGenerateLessonTool — prep tools only callable on-demand

Status: claimed by vision-solidifier at 2026-10-16T18:41:39Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Lesson pre-generation (blocks, examples, exercises, homework, recap scaffolds)
> ahead of each scheduled lesson."

> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent
> background queue): … Lesson pre-generation … Mastery/plan refresh."

`agent_must_read.md` §33–39 (teaching mode):
> "dynamically generate the lesson plans and goals beforehand, teach concepts
> interactively, explain ideas step-by-step, adapt explanations to student
> understanding, provide examples, assign exercises and homework during and after
> class."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

## Closeness: MISSING

`TutorService.endLesson()` (`tutor_service.dart:285-304`) calls
`_enqueueBackgroundTasks(session)` (line 300), which delegates three off-period tasks:

1. `_enqueueAdherenceCheck` — checks adherence (no prep tool exists for this; reasonable).
2. `_enqueueWeakTopicAnalysis` (`tutor_service.dart:462-473`) — enqueues a raw callback that
   calls `_masteryService.getWeakTopics(studentId)` inline.
3. `_enqueueNextTopicPrep` (`tutor_service.dart:475-510`) — creates a **placeholder `Lesson`**
   with hardcoded text: `"Pre-generated lesson for ${nextTopic.topicId}. Open to start
   learning."` (line 494), then persists it via `_lessonRepository.create(lesson)`.

Neither task invokes the registered prep tools. `PreGenerateLessonTool`
(`pre_generate_lesson_tool.dart`) — which generates real lesson blocks, examples,
exercises, homework, and recap scaffolds via `LessonAgentService.generateLesson()` — is
registered in `llmAgentToolsProvider` (`llm_agent_providers.dart:122-127`) but is **only
reachable when the mentor agent calls it on-demand during chat**. There is no production
code path that auto-triggers it post-lesson.

Similarly, `RefreshMasteryTool` (`refresh_mastery_tool.dart:72-142`) — which performs weak-topic
analysis and at-risk question identification — is registered
(`llm_agent_providers.dart:128-134`) but is never called from `TutorService`. The
`_enqueueWeakTopicAnalysis` callback reimplements its logic as a raw, untracked closure with
no task type attribution, no budget checking, and no usage recording.

The vision requires that lesson pre-generation and mastery refresh happen **off-period**
(§4.1) so live lessons start with rich, pre-built material. Instead, TutorService creates
a one-line placeholder and a raw mastery callback — neither goes through the prep tool
framework that provides token estimation, budget enforcement, task tracking, and proper
category attribution.

## Severity

Major — the "preparation dominates tokens" thesis is undermined at the primary trigger site.
Post-lesson prep — the most natural off-period moment — produces placeholder content instead
of the rich, pre-validated materials the vision demands.

## Affected area

- `lib/features/teaching/services/tutor_service.dart:285-304` — `endLesson()` calls
  `_enqueueBackgroundTasks(session)` at line 300.
- `lib/features/teaching/services/tutor_service.dart:430-447` —
  `_enqueueBackgroundTasks` delegates to adherence/weak-topic/next-topic enqueue methods.
- `lib/features/teaching/services/tutor_service.dart:475-510` —
  `_enqueueNextTopicPrep`: creates a `Lesson` with a single placeholder `LessonBlock` whose
  content is `"Pre-generated lesson for ${nextTopic.topicId}. Open to start learning."`
  (line 494). Calls `_lessonRepository.create(lesson)` with no real content generation.
- `lib/features/teaching/services/tutor_service.dart:462-473` —
  `_enqueueWeakTopicAnalysis`: enqueues a raw `() async { await
  _masteryService.getWeakTopics(studentId); }` callback — no task tracking, no budget
  check, no usage recording.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:70-149` —
  `PreGenerateLessonTool.execute()` calls `LessonAgentService.generateLesson()` to
  produce real lesson blocks with examples, exercises, and recap; creates an `LlmTask`
  with `feature: 'lesson_prep'`, `taskType: 'lesson_prep'` (lines 98-103); checks
  `PrepBudgetService.canSpend()` (lines 84-96); records usage under
  `prepCategory.taskTypeKey` (lines 123-132). **Never called from TutorService.**
- `lib/features/mentor/services/tools/refresh_mastery_tool.dart:72-142` —
  `RefreshMasteryTool.execute()` performs weak-topic analysis; creates an `LlmTask` with
  `taskType: 'background'` (lines 94-98); records usage (lines 119-128). **Never called from
  TutorService.**
- `lib/core/providers/llm_agent_providers.dart:108-134` — all four prep tools are
  registered in `llmAgentToolsProvider`, making them callable by the mentor via
  `AgentLoop`. No production code path besides the mentor chat invokes them.
- `lib/core/services/llm_agent/llm_agent.dart:72-77` —
  `enqueueBackgroundTask` has no prep-tool-aware variant; TutorService cannot delegate
  to the prep tools through the agent.

## Student impact

A student finishes a lesson on "Chemical Bonding." `TutorService.endLesson()` triggers
`_enqueueNextTopicPrep`, which writes a lesson record containing only the text
"Pre-generated lesson for bonding. Open to start learning." When the student starts the
next lesson, the tutor has no pre-built blocks, examples, exercises, or homework — it must
generate everything live from scratch, burning tokens during the lesson rather than in the
off-period (contradicting §4's token principle). The weak-topic reanalysis runs as an
untracked raw callback, so the student cannot see it in the task manager or attribute its
(spendless but still measurable) execution to a category.

## Steps to reproduce (real student journey)

1. Student completes a lesson; `TutorService.endLesson()` fires.
2. `_enqueueNextTopicPrep` (`tutor_service.dart:475`) enqueues a callback that:
   a. Calls `_masteryService.getWeakTopics()` to find the next weak topic.
   b. Creates a `Lesson` with a single placeholder block: content
      `"Pre-generated lesson for ${nextTopic.topicId}. Open to start learning."`
   c. Persists it via `_lessonRepository.create(lesson)`.
3. Student opens the Lessons list and finds the "pre-generated" lesson contains
   only the placeholder text — no blocks, examples, exercises, or recap.
4. Student starts that lesson; the tutor must generate all content live because no
   real prep occurred.
5. In the `LlmTaskManagerScreen`, the next-topic-prep task shows as a generic
   `background` task (see `prep-enqueue-prep-tool-not-wired`) with no prep-category
   attribution and no budget check.

## Expected per vision vs Actual

- **Expected:** `TutorService.endLesson()` enqueues a `PreGenerateLessonTool` task via
  the idle executor (or via `AgentLoop`-driven off-period prep) so that real lesson blocks,
  examples, exercises, homework, and recap scaffolds are generated ahead of the next
  lesson. `_enqueueWeakTopicAnalysis` invokes `RefreshMasteryTool` (or its underlying
  `RefreshMasteryTool.execute()`) to benefit from the tool's task tracking, budget
  checking, and usage recording. Both tasks appear in `LlmTaskManagerScreen` under their
  correct prep category (`lesson_prep`, `mastery_refresh`/`background`).
- **Actual:** `_enqueueNextTopicPrep` writes a one-line placeholder `Lesson`
  (`tutor_service.dart:475-510`). `_enqueueWeakTopicAnalysis` runs a raw
  `_masteryService.getWeakTopics()` callback with no task tracking or budget
  enforcement. Neither prep tool is invoked from the teaching flow
  (`pre_generate_lesson_tool.dart:71-149`, `refresh_mastery_tool.dart:73-142`).

## Code analysis

- `lib/features/teaching/services/tutor_service.dart:285-304` — `endLesson()` calls
  `_enqueueBackgroundTasks(session)` at line 300.
- `lib/features/teaching/services/tutor_service.dart:462-473` —
  `_enqueueWeakTopicAnalysis` body:
  ```dart
  _llmAgent!.enqueueBackgroundTask(
    'Post-lesson weak topic reanalysis',
    () async {
      await _masteryService.getWeakTopics(session.studentId);
    },
  );
  ```
  No taskType, no budget check, no `RefreshMasteryTool` invocation.
- `lib/features/teaching/services/tutor_service.dart:475-510` —
  `_enqueueNextTopicPrep` body:
  ```dart
  final lesson = Lesson(
    id: const Uuid().v4(),
    ...
    blocks: [
      LessonBlock(
        ...
        type: LessonBlockType.text,
        content: 'Pre-generated lesson for ${nextTopic.topicId}. '
                  'Open to start learning.',
        order: 0,
      ),
    ],
    ...
  );
  await _lessonRepository.create(lesson);
  ```
  Hardcoded placeholder content; no `PreGenerateLessonTool` call.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:106-112` —
  `PreGenerateLessonTool.execute()` calls `_lessonAgentService.generateLesson()`
  which returns a `Lesson` with multiple blocks (slides, examples, exercises,
  homework, recap). Never called from `TutorService`.
- `lib/features/mentor/services/tools/refresh_mastery_tool.dart:102-114` —
  `RefreshMasteryTool.execute()` calls `_masteryService.getWeakTopics()` and
  `getAtRiskQuestions()`, creating a tracked `LlmTask` with `taskType:
  'background'` (line 97). Never called from `TutorService`.
- `lib/core/providers/llm_agent_providers.dart:122-134` — both tools are
  registered in `llmAgentToolsProvider` but are only reachable via the mentor chat
  `AgentLoop`, not from `TutorService.endLesson()`.

## Solidification criteria

After a lesson ends, `TutorService.endLesson()` invokes `PreGenerateLessonTool`
(or its `LessonAgentService.generateLesson()` directly) to produce a real lesson
with multiple block types, not a one-line placeholder. The generated lesson is
persisted and contains structured blocks (exercises, examples, recap).
`_enqueueWeakTopicAnalysis` either calls `RefreshMasteryTool.execute()` or
delegates to the idle executor's prep-tool path (see
`prep-enqueue-prep-tool-not-wired`). A service test asserts that the persisted
lesson contains more than just the placeholder text — it has blocks of types
beyond `LessonBlockType.text`. A widget test asserts that a student starting
the next lesson sees pre-built content immediately, not "Pre-generated lesson
for X."
