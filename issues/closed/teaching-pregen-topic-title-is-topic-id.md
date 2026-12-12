# Pre-generated lesson for next weak topic gets topicId as topicTitle instead of a human-readable title

Status: claimed by solidifier at 2026-10-20T03:53:48Z
## Vision ref

`docs/vision_next_term.md` §4.1:
> "Lesson pre-generation (blocks, examples, exercises, homework, recap scaffolds) ahead of
> each scheduled lesson."

`agent_must_read.md` §33:
> "dynamically generate the lesson plans and goals beforehand"

## Closeness: FRAGILE

`TutorService.generateNextTopicLesson()` (`tutor_service.dart:535-586`) runs as an
off-period prep task (`_enqueueNextTopicPrep`, `tutor_service.dart:588-603`) that finds the
student's next weak topic and pre-generates a lesson via `PreGenerateLessonTool`. When the
tool is available it is invoked correctly at `tutor_service.dart:543-551`; however, the
`topicTitle` argument is set to `nextTopic.topicId` (`tutor_service.dart:547`), which is a
machine identifier — `MasteryState` has no `topicTitle` field
(`mastery_state_model.dart:11-96`). The `PreGenerateLessonTool.execute()`
(`pre_generate_lesson_tool.dart:71-74`) requires a non-empty `topicTitle` and passes it
through to `LessonAgentService.generateLesson()`
(`lesson_agent_service.dart:57,62: title: topicTitle`), so the resulting `Lesson.title`
becomes a raw topic ID such as `"topic_ab12cd"` instead of a human-readable label such as
`"Chemical Bonding"`. The lesson then surfaces in the lesson list, the dashboard's
"next up" card, and onboarding nudges with a meaningless identifier as its title.

This is fragile rather than missing: the wiring is correct (the tool is called, budget is
enforced, tokens are attributed), but the wrong field is used as the title, producing
correctly-structured lessons with unusable titles. The closed issue
`teaching-tutor-post-lesson-prep-placeholder.md` fixed the *separate* problem of the
post-lesson prep path creating one-line placeholders; this title bug was not addressed
and no other open or closed issue covers it.

## Severity

Minor — lessons are correctly generated with real blocks, but their titles are opaque
topic IDs, degrading the lesson list, dashboard "next up" card, and notification quality.

## Affected area

- `lib/features/teaching/services/tutor_service.dart` — `generateNextTopicLesson()` (line 547)
- `lib/core/data/models/mastery_state_model.dart` — `MasteryState` has no `topicTitle` (lines 11-96)
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart` — `execute()` requires `topicTitle` (lines 71-74)
- `lib/features/lessons/services/lesson_agent_service.dart` — uses `topicTitle` as `Lesson.title` (line 62)

## Description

1. `TutorService._enqueueNextTopicPrep()` (`tutor_service.dart:588-603`) enqueues a prep
   task that calls `generateNextTopicLesson(session)`.

2. `generateNextTopicLesson()` (`tutor_service.dart:535-586`) retrieves weak topics via
   `_masteryService.getWeakTopics()` (line 537), yielding `MasteryState` objects.

3. When `_preGenerateLessonTool` is available, it calls:
   ```dart
   await _preGenerateLessonTool.execute({
     'subjectId': subjectId,
     'topicId': nextTopic.topicId,
     'topicTitle': nextTopic.topicId,   // line 547 — BUG
     'localeName': _localeName,
   });
   ```

4. `MasteryState` (`mastery_state_model.dart:11-96`) stores `topicId` (HiveField 1) but has
   **no `topicTitle`** property. The only string identifier available is the machine `topicId`.

5. `PreGenerateLessonTool.execute()` (`pre_generate_lesson_tool.dart:77`) validates
   `topicTitle` is non-empty — `topicId` always is, so the check passes — and forwards it to
   `LessonAgentService.generateLesson()` (`lesson_agent_service.dart:57`).

6. `LessonAgentService.generateLesson()` (`lesson_agent_service.dart:59-71`) creates:
   ```dart
   Lesson(
     ...
     title: topicTitle,   // line 62 — becomes the topicId
     topicId: topicId,
     ...
   )
   ```

7. The resulting `Lesson` has `title` set to a topic ID (e.g. `"topic_a1b2c3"`) instead of a
   human-readable subject/topic name (e.g. `"Biology → Cell Structure"`).

8. This lesson surfaces in the lesson list (`lesson_list_screen.dart:49` filters by
   `topicId`), the dashboard "next up" card (which falls back to `topicId` at
   `next_up_card.dart:90`), and the lesson-ready notification
   (`notification_service.dart:554`).

## Student impact

A student finishes a lesson. During off-periods, a new lesson is pre-generated for their next
weak topic. When the student opens the Lessons screen or sees the dashboard "next up" card,
they see lesson titles like `topic_7f3e9a` instead of `Cell Structure` or `Chemical Bonding`.
The lesson-ready notification email/push also uses the opaque identifier. The lesson content
(blocks, exercises, etc.) is correctly generated — only the title is wrong — making the
platform feel unfinished and the lesson list confusing.

## Steps to reproduce

1. Student completes a lesson; `endLesson()` fires `_enqueueNextTopicPrep`
   (`tutor_service.dart:588`).
2. `_enqueueNextTopicPrep` calls `generateNextTopicLesson(session)` (`tutor_service.dart:590`).
3. `generateNextTopicLesson` calls `_masteryService.getWeakTopics()` (line 537) → returns
   `MasteryState` objects (no `topicTitle` field).
4. When `_preGenerateLessonTool` is wired, it passes `'topicTitle': nextTopic.topicId`
   (`tutor_service.dart:547`).
5. `PreGenerateLessonTool.execute` → `LessonAgentService.generateLesson` → `Lesson.title:
   topicTitle` (`lesson_agent_service.dart:62`).
6. The lesson is persisted with a title that is a raw topic ID; the student sees it in the
   lesson list, dashboard "next up" card, and notifications.

## Expected per vision vs Actual in code

- **Expected:** The pre-generated lesson's `topicTitle` is a human-readable label resolved
  from the topic repository (e.g. `Topic.title`), not the raw `topicId`.
- **Actual:** `nextTopic.topicId` (a `MasteryState` field with no `topicTitle` equivalent) is
  passed as `topicTitle` at `tutor_service.dart:547`, so the lesson title is a machine
  identifier.

## Code analysis (file:line)

- `lib/features/teaching/services/tutor_service.dart:547` — `'topicTitle': nextTopic.topicId`;
  `nextTopic` is `MasteryState`.
- `lib/core/data/models/mastery_state_model.dart:11-96` — `MasteryState` has `topicId`
  (HiveField 1) but **no `topicTitle`** field anywhere in the class.
- `lib/core/data/models/mastery_state_model.dart:113-134` — `toJson()` serialises only
  `topicId`, no title.
- `lib/core/data/models/mastery_state_model.dart:136-157` — `fromJson()` reads only `topicId`.
- `lib/core/data/models/mastery_state_model.dart:159-203` — `copyWith()` has no `topicTitle`
  parameter.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:77` — validation checks
  `topicTitle.isEmpty` but `topicId` is never empty, so the bug passes validation.
- `lib/features/lessons/services/lesson_agent_service.dart:62` — `title: topicTitle` stores
  the wrong value.
- `lib/features/dashboard/presentation/widgets/next_up_card.dart:90` — dashboard falls back
  to `topicId` when `topicTitle` is absent, showing the opaque ID.
- `lib/core/services/notification_service.dart:554` — notification uses `topicTitle`, which
  for these lessons is the topic ID.

## Solidification criteria

`generateNextTopicLesson()` resolves a human-readable topic title before calling
`PreGenerateLessonTool`: it queries the `TopicRepository` (or the lesson agent's service)
for the topic matching `nextTopic.topicId` within `subjectId` and passes `topic.title` as
`topicTitle`. When no title can be resolved, it falls back to the topic ID with a clear
label (e.g. the subject title + topic ID) rather than silently using the bare ID. A unit
test on `generateNextTopicLesson` with a fake `TopicRepository` verifies the passed
`topicTitle` matches the resolved title, and the persisted `Lesson.title` is human-readable.
