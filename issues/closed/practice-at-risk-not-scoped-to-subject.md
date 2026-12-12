# At-risk practice mode returns cross-syllabus questions — no subject scoping
Status: claimed by sk-vision-builder at 2026-10-16T17:05:27Z
## Vision ref

`agent_must_read.md`:
> "The system should allow student to learn and track from multiple syllabi
> simultaneously."

> "Adaptive practice should be a major component: the system should continuously
> test understanding, focus on weak areas, revisit old content intelligently."

`docs/vision_next_term.md` §3.1 (Scenario simulations — tool/context audit):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

## Closeness: DRIFTING

The `at_risk` practice mode in `CreatePracticeSessionTool` exists as a first-class
mode (the parameter schema at `create_practice_session_tool.dart:50-55` lists
`at_risk` among the five modes, and the description at `create_practice_session_tool.dart:38-42`
describes it as "questions about to lose mastery"), but **it completely ignores
the multi-syllabus contract**. The `subjectId` parameter is documented as "Required
for all modes except at_risk" (`create_practice_session_tool.dart:66`), and the
`at_risk` branch at line 129-132 calls `_createAtRiskSession(questionCount: questionCount)`
with no `subjectId` at all. `_createAtRiskSession` then fetches ALL at-risk questions
for the student across ALL subjects via `_masteryService.getAtRiskQuestions(studentId)`
(line 307), matches them against the entire question bank without a subject filter
(line 323-325), and returns a mixed bag of cross-syllabus questions.

We are getting closer on practice infrastructure (five modes wired, tool registered,
scorer integrated), but the at_risk mode — the single most syllabus-sensitive mode,
since it identifies questions about to lose mastery in a specific subject — silently
violates multi-syllabus isolation. A student studying IB Math and IB History cannot
get at-risk practice scoped to just one syllabus.

## Severity

Major — multi-syllabus correctness broken for at-risk practice sessions.

## Affected area

- `lib/features/mentor/services/tools/create_practice_session_tool.dart:64-67` —
  `subjectId` parameter explicitly documented as "Required for all modes except `at_risk`",
  excluding at_risk from subject scoping.
- `lib/features/mentor/services/tools/create_practice_session_tool.dart:129-132` —
  the `at_risk` branch calls `_createAtRiskSession(questionCount: questionCount)`,
  passing no `subjectId`.
- `lib/features/mentor/services/tools/create_practice_session_tool.dart:301-350` —
  `_createAtRiskSession()` does not accept `subjectId`, calls
  `_masteryService.getAtRiskQuestions(studentId)` with no subject filter, and
  filters fetched questions by `atRiskIds.contains(q.id)` without a `subjectId`
  check.
- `lib/core/services/mastery_graph_service.dart:155-162` —
  `getAtRiskQuestions(String studentId)` accepts no `subjectId` parameter, unlike
  `getWeakTopics(String studentId, {String? subjectId})` which does.
- `lib/core/data/repositories/question_mastery_state_repository.dart:82-97` —
  `getAtRiskQuestions` filters only by `studentId` and `masteryLevel < threshold`;
  `QuestionMasteryState` has no `subjectId` field (model at `question_mastery_state_model.dart:4-66`).
- `lib/features/mentor/services/tools/get_weak_topics_tool.dart:42` —
  also calls `getAtRiskQuestions(studentId)` unscoped; this call site is a
  secondary victim but not the primary practice-mode gap.

## Student impact

A student studying both IB Math and IB History asks the mentor "Give me at-risk
practice for Chemistry." The mentor calls `create_practice_session` in `at_risk`
mode (which doesn't even accept `subjectId`). The session returns a mix of
at-risk questions from Math, Chemistry, and History — the student cannot tell
which syllabus a question belongs to, and the adaptive scorer mixes topics from
different subjects. The student loses the syllabus isolation that
multi-syllabus tracking promises.

## Steps to reproduce

1. Student has two subjects active (e.g. IB Math and IB Chemistry), each with
   questions and varying mastery states below the 0.5 at-risk threshold.
2. In the mentor chat, request: "Create a practice session for my at-risk
   Chemistry questions."
3. The mentor calls `create_practice_session` with `mode: 'at_risk'`. The tool
   has no `subjectId` argument for this mode (it's documented as optional).
4. `_createAtRiskSession` fetches ALL at-risk questions for the student via
   `getAtRiskQuestions(studentId)` — no subject filter exists.
5. Questions from both Math and Chemistry are returned in a single session with
   no subject scoping.

## Expected per vision vs Actual

- **Expected:** `at_risk` mode accepts an optional `subjectId`, fetches at-risk
  questions scoped to that subject, and returns only questions belonging to it.
  `getAtRiskQuestions` and `CreatePracticeSessionTool._createAtRiskSession` accept
  a `subjectId` parameter, mirroring the pattern already used by
  `_createWeakAreasSession` (lines 195-256) which does scope questions by
  `q.subjectId == subjectId` (line 226).
- **Actual:** `subjectId` is explicitly excluded from at_risk mode
  (`create_practice_session_tool.dart:66`).
  `getMasteryStateRepository.getAtRiskQuestions` has no subject filter
  (`question_mastery_state_repository.dart:87-90`).
  `_createAtRiskSession` returns cross-subject questions
  (`create_practice_session_tool.dart:320-325`).

## Code analysis

- `lib/features/mentor/services/tools/create_practice_session_tool.dart:64-67`:
  `'subjectId'` description: "Subject ID. Required for all modes except at_risk."
- `lib/features/mentor/services/tools/create_practice_session_tool.dart:129-132`:
  `case 'at_risk': return await _createAtRiskSession(questionCount: questionCount);`
  — no `subjectId` passed.
- `lib/features/mentor/services/tools/create_practice_session_tool.dart:301-350`:
  `_createAtRiskSession({required int questionCount})` — signature has no `subjectId`;
  line 307 calls `getAtRiskQuestions(studentId)` unscoped;
  line 323-325 filters by `atRiskIds.contains(q.id)` with no `subjectId` check.
- `lib/core/services/mastery_graph_service.dart:155-162`:
  `getAtRiskQuestions(String studentId, {double threshold = 0.5})` — no `subjectId`.
- `lib/core/data/repositories/question_mastery_state_repository.dart:82-97`:
  `getAtRiskQuestions` filters by `s.studentId == studentId && s.masteryLevel < threshold`
  — no subject dimension.
- `lib/core/data/models/question_mastery_state_model.dart:4-66`:
  `QuestionMasteryState` has `studentId` (HiveField 0) and `questionId` (HiveField 1)
  but no `subjectId` — so even a subject filter would need a join with the question bank.
- `lib/core/data/models/question_model.dart:22`:
  `Question` has `subjectId` (line 22) — so post-fetch filtering by `q.subjectId`
  is feasible without a model change, matching the weak_areas pattern at line 226.

## Solidification criteria

A student with two active syllabi requests at-risk practice scoped to one subject.
The mentor calls `create_practice_session` with `mode: 'at_risk'` and a `subjectId`.
Only questions belonging to that subject are returned. The at-risk question IDs are
filtered against the question bank with a `q.subjectId == subjectId` check (or
`getAtRiskQuestions` accepts a `subjectId` parameter if the model is extended).
A unit test on `CreatePracticeSessionTool` feeds two subjects' worth of at-risk
questions into fake repos and asserts that the at_risk session returns only the
requested subject's questions. The `subjectId` parameter schema is updated from
"Required for all modes except at_risk" to "Required for all modes" — or at
minimum, at_risk accepts and applies it.
