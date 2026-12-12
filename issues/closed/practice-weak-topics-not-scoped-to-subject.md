# Weak topics and GetWeakTopicsTool return cross-subject data — no subject scoping for multi-syllabus students

Status: claimed by sk-practice-2 at 2026-10-15T23:13:22Z
## Vision ref

`agent_must_read.md`:
> "Adaptive practice should be a major component: the system should continuously
> test understanding, focus on weak areas, revisit old content intelligently,
> and optimize for retention and mastery rather than simple completion."

> "The system should allow student to learn and track from multiple syllabi
> simultaneously."

`docs/vision_next_term.md` §4.1:
> "Mastery/plan refresh (weak-topic analysis, readiness scoring, roadmap
> adjustment proposals — never silent commits)."

## Closeness: DRIFTING

Weak-topic analysis exists and is wired into the mentor context, the engagement
scheduler, the readiness scorer, and multiple agent tools — but **every call site
retrieves weak topics for the entire student (all subjects) with no subject
filter**. The `MasteryState` model stores `topicId` but **no `subjectId` field**,
so `MasteryStateRepository.getWeakTopics` can only filter by `studentId`
(`filterBy((s) => s.studentId, studentId)` at `mastery_state_repository.dart:76`).
The `GetWeakTopicsTool` exposes an empty parameter schema (`'properties': {}` at
`get_weak_topics_tool.dart:23-27`), so the LLM cannot ask for weak topics in a
specific subject. The `CreatePracticeSessionTool._createWeakAreasSession`
accepts a `subjectId` parameter but then calls the unscoped `getWeakTopics` at
`create_practice_session_tool.dart:206` and only filters **questions** by subject
(line 223), leaving the weak-topic list itself cross-subject.

The codebase is getting closer on data-layer scoping (e.g. dashboard cards
correctly use `topicIds.contains(m.topicId)` per `dashboard_data_providers.dart:461`),
but the mastery state layer and its agent-tool wrappers never adopted the same
pattern, creating an inconsistency that directly undermines multi-syllabus
adaptive practice.

## Severity

Major — a student with multiple syllabi cannot identify which subject needs
attention; weak-topic nudges and practice sessions mix topics from different
subjects.

## Affected area

- `lib/core/data/repositories/mastery_state_repository.dart:74-85` — `getWeakTopics(String studentId)` filters only by studentId.
- `lib/core/data/models/mastery_state_model.dart:12-90` — `MasteryState` has `topicId` (HiveField 1) but no `subjectId`.
- `lib/core/services/mastery_graph_service.dart:167-169` — `getWeakTopics` proxy passes through without subject.
- `lib/features/mentor/services/tools/get_weak_topics_tool.dart:23-32` — empty parameters, calls unscoped `getWeakTopics`.
- `lib/features/mentor/services/tools/create_practice_session_tool.dart:206` — `_createWeakAreasSession` calls `getWeakTopics(studentId)` without subject, then filters questions by `subjectId` at line 223 while the weak-topic list remains cross-subject.
- `lib/features/mentor/services/mentor_context_builder.dart:228` — `_loadWeakTopics()` calls unscoped `getWeakTopics`.
- `lib/core/services/engagement_scheduler.dart:463,639` — `_sendWeakTopicNudges` and `getWeeklyDigest` call unscoped `getWeakTopics`.

## Student impact

A student studying both IB Math and IB Chemistry has 5 weak topics in Math and 3
in Chemistry. When they ask the mentor "what are my weak topics?" or request a
weak-areas practice session in Chemistry, the system returns all 8 weak topics
across both subjects. The student cannot tell which topics belong to which
subject, and the practice session may include questions from the wrong syllabus.
The engagement scheduler sends a single weekly digest listing the combined weak
count with no subject breakdown.

## Steps to reproduce

1. Student has two subjects (e.g. Math and Chemistry), each with topics and
   some mastery states with accuracy < 70%.
2. Open mentor chat and type: "What are my weak areas in Chemistry?"
3. Observe: the mentor (via `GetWeakTopicsTool`) returns weak topics from ALL
   subjects — the tool has no `subjectId` parameter.
4. Alternatively, request a weak-areas practice session in Chemistry —
   `CreatePracticeSessionTool._createWeakAreasSession` (line 206) fetches all
   weak topics unscoped, then filters questions by `subjectId` (line 223), but
   the weak-topic count and list still include topics from other subjects.

## Expected per vision vs Actual

- **Expected:** `getWeakTopics` accepts an optional `subjectId`; when provided,
  returns only mastery states for topics belonging to that subject.
  `MasteryState` has a `subjectId` field enabling subject-scoped queries.
  `GetWeakTopicsTool` accepts an optional `subjectId` parameter so the LLM can
  ask "weak topics in Chemistry." `CreatePracticeSessionTool` fetches weak
  topics scoped to the requested subject.
- **Actual:** `MasteryState` has no `subjectId` field.
  `getWeakTopics(String studentId)` (`mastery_state_repository.dart:74`) filters
  only by `studentId`. `GetWeakTopicsTool` parameters are empty (`get_weak_topics_tool.dart:23-27`).
  `CreatePracticeSessionTool._createWeakAreasSession` calls `getWeakTopics(studentId)`
  at line 206 without subject, mixing cross-subject weak topics with subject-filtered
  questions at line 223 — a numerator/denominator mismatch.

## Code analysis

- `lib/core/data/models/mastery_state_model.dart:14-17` — fields are
  `studentId` (HiveField 0), `topicId` (HiveField 1); **no `subjectId`**.
- `lib/core/data/repositories/mastery_state_repository.dart:74-76` —
  `getWeakTopics(String studentId)` → `filterBy((s) => s.studentId, studentId)`.
- `lib/features/mentor/services/tools/get_weak_topics_tool.dart:23-32` —
  `'properties': {}` (empty); calls `_masteryService.getWeakTopics(studentId)`.
- `lib/features/mentor/services/tools/create_practice_session_tool.dart:195-223` —
  `_createWeakAreasSession({subjectId, questionCount})` accepts subjectId but
  calls `getWeakTopics(studentId)` at line 206 (unscoped), then filters questions
  by `q.subjectId == subjectId` at line 223 — weak-topic list itself is
  cross-subject.
- `lib/features/mentor/services/mentor_context_builder.dart:226-231` —
  `_loadWeakTopics()` calls `_masteryService.getWeakTopics(_plannerService.studentId)` with no subject.
- `lib/core/services/engagement_scheduler.dart:463` —
  `_sendWeakTopicNudges` calls `getWeakTopics(studentId)` unscoped.
- `lib/core/services/study_progress_tracker.dart:506` —
  `getRecommendations` calls `getWeakTopics(studentId)` unscoped.
- `lib/core/data/repository.dart:108-110` — `filterBy<K>` already supports
  filtering by any field; `getWeakTopics` could filter by `subjectId` if the model
  carried it.
- `lib/features/dashboard/providers/dashboard_data_providers.dart:461-463` —
  the correct subject-scoping pattern (`topicIds.contains(m.topicId)`) already
  exists in the dashboard layer, never ported to the mastery layer.

## Solidification criteria

A student asks the mentor "what are my weak topics in Chemistry?" and receives
only Chemistry topics. `MasteryState` has a `subjectId` field persisted alongside
`topicId`. `getWeakTopics(String studentId, {String? subjectId})` returns only
topics belonging to the subject when `subjectId` is provided.
`GetWeakTopicsTool` accepts an optional `subjectId` argument and forwards it.
`CreatePracticeSessionTool._createWeakAreasSession` fetches weak topics scoped to
the requested subject so the numerator and denominator agree. The engagement
scheduler's weekly digest lists per-subject weak topic counts. A unit test on
`MasteryStateRepository.getWeakTopics` with a fake box containing states for two
subjects asserts that the `subjectId` filter returns only the requested subject's
topics.
