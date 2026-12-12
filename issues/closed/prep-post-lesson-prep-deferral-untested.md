# TutorService.endLesson does not test that post-lesson prep is deferred to the IdleExecutor — off-period next-topic/adherence/weak-topic generation is unasserted
Status: claimed by sk-solidifier at 2026-10-20T14:03:49Z (took over from sk-builder, stale)
## Vision ref

`docs/vision_next_term.md` §0 (Token principle):
> "preparation of courses must take the **majority of tokens**, not live chat."

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue):
> … Lesson pre-generation (blocks, examples, exercises, homework, recap) ahead of each scheduled lesson.
> … Mastery/plan refresh (weak-topic analysis, readiness scoring, roadmap adjustment proposals — never silent commits)."

`docs/vision_next_term.md` §4.4 acceptance #3:
> "Heavy prep defers under simulated CPU pressure (fake monitor → scheduler test), resumes when pressure clears."

## Closeness

FRAGILE — the post-lesson off-period deferral is correctly **wired** in production
(`TutorService.endLesson` → `_enqueueBackgroundTasks` → `LlmAgent.enqueuePrepTask` →
`IdleExecutor.enqueuePrepTool`, including the §4.2 budget/quiet-hours/CPU/per-subject gates),
but the `TutorService` unit tests **never exercise or assert it**. Every `endLesson` test
constructs `TutorService` *without* an `llmAgent`, so `_enqueueBackgroundTasks` is a silent
no-op (`if (_llmAgent == null) return;`). The deferral *mechanism* is tested in isolation at
two lower layers (`AgentLoop` deferral in `agent_loop_test.dart:716`; `LlmAgent.enqueuePrepTool`
delegation in `llm_agent_test.dart:195-209`; `IdleExecutor` deferral in
`idle_executor_test.dart:367`), but no test proves that **ending a real tutoring lesson**
actually enqueues next-topic prep / adherence checks / weak-topic reanalysis onto the
IdleExecutor. A single-line regression removing `tutor_service.dart:367` would silently
disable all post-lesson off-period prep with zero test coverage — directly undermining the
§0/§4.1 thesis that preparation dominates tokens off-period.

## Severity

High — not a crash, but a silent failure mode: if the enqueue call were removed or the
`llmAgent` wiring regressed, the student's next-topic lessons, post-lesson adherence
updates, and weak-topic reanalysis would never be generated off-period. The student would
see stale adherence numbers, no pre-built next lessons, and weak-topic drift — all while
the §0 "preparation dominates" counters look healthy (because other prep paths still run).

## Affected area

- `lib/features/teaching/services/tutor_service.dart:352` — `endLesson()` entry point.
- `lib/features/teaching/services/tutor_service.dart:367` — `await _enqueueBackgroundTasks(session);`
  (the call that is never asserted).
- `lib/features/teaching/services/tutor_service.dart:514-519` — `_enqueueBackgroundTasks`
  body: `if (_llmAgent == null) return;` then three `enqueuePrepTask` calls.
- `lib/features/teaching/services/tutor_service.dart:522` — `_llmAgent!.enqueuePrepTask('Post-lesson adherence update', ...)`
  (`feature`/`taskType: background`).
- `lib/features/teaching/services/tutor_service.dart:542` — `_llmAgent!.enqueuePrepTask('Post-lesson weak topic reanalysis', ...)`.
- `lib/features/teaching/services/tutor_service.dart:649` — `_llmAgent!.enqueuePrepTask('Next topic lesson prep', ...)`
  (`feature`/`taskType: lesson_prep`, `subjectId: session.subjectId`).
- `lib/core/services/llm_agent/llm_agent.dart:91` — `enqueuePrepTask` delegates to
  `IdleExecutor.enqueuePrepTool` (tested at this layer only).
- `lib/core/services/llm_agent/idle_executor.dart:206-211,240-255` — CPU/quiet-hours/per-subject/budget gates.
- `test/features/teaching/services/tutor_service_test.dart:529,531-561` — `setUp` builds
  `TutorService(database:, llmService:, masteryService:, spacedRepetitionService:, modelId:,
  exerciseEvaluator:, conversationRepository:, planOrchestrator:)` — **no `llmAgent` arg**,
  so `_llmAgent` is null.
- `test/features/teaching/services/tutor_service_test.dart:1088` — `group('endLesson')` has 8 tests;
  none assert `enqueuePrepTask`/`_enqueueBackgroundTasks`.
- (Control: the `generateNextTopicLesson` group at `tutor_service_test.dart:1463+` tests the
  `PrepTool` *directly* — it does not exercise the deferral/enqueue path.)

## Description

`TutorService.endLesson` is the live→off-period handoff: when a student ends a tutoring
session, the service enqueues three pieces of heavy prep onto the `IdleExecutor` so they run
while the student is away — post-lesson adherence check, weak-topic reanalysis, and
next-topic lesson pre-generation (§4.1). Each of these is a `PrepTool`/heavy task governed
by the §4.3 CPU/battery gate and the §4.2 quiet-hours / per-subject / budget gates inside
`IdleExecutor`.

The wiring is present and correct (`tutor_service.dart:367` + `llm_service_test.dart` not
needed — production `llmAgentProvider` at `llm_agent_providers.dart:347-359` injects a fully
gated `IdleExecutor`). However, the `TutorService` test setup (`tutor_service_test.dart:552`)
constructs the service with no `llmAgent`, and `_enqueueBackgroundTasks` short-circuits on
`_llmAgent == null` (`tutor_service.dart:515`). Consequently the `endLesson` tests assert
session save, mastery, confidence, recap — but **never** assert that the three prep tasks are
enqueued. There is no `FakeIdleExecutor` / `FakeLlmAgent` capturing `enqueuePrepTask` calls
in the `endLesson` group.

The deferral *behavior* is only proven at lower layers: `agent_loop_test.dart` proves a
`PrepTool` emitted by the LLM is deferred to the `IdleExecutor` instead of run synchronously
(lines 677, 716); `llm_agent_test.dart` proves `enqueuePrepTask` delegates to
`IdleExecutor.enqueuePrepTool` with the right `feature`/`taskType`/`subjectId` (lines
195-209). Nothing connects "student ends lesson" → "three prep tasks land in the queue."

## Student impact

A student finishes a 45-minute session on Newton's Laws and ends the lesson. `TutorService`
intends to, off-period, (a) refresh plan adherence, (b) re-analyze weak topics, and
(c) pre-build the next lesson for their weakest topic — all deferred to the
`IdleExecutor` so they don't stall the live turn. Because this handoff is untested, a future
refactor that drops `tutor_service.dart:367` (or nulls the `llmAgent` wiring) makes all three
silently stop. The student then attends their next lesson with no pre-built content, an
adherence score that stopped updating, and weak-topic analysis that went stale — while the
LLM Task Manager still shows healthy "background" spend from other paths, hiding the gap.
The §0 thesis ("preparation dominates tokens") is then false for the post-lesson cohort
without any signal.

## Steps to reproduce (real student journey)

1. Student configures an API key + mentor model (so `llmAgentProvider` builds a real
   `LlmAgent` in `llm_agent_providers.dart:347`).
2. Student starts and runs a tutoring lesson (`TutorService.startLesson`) via the
   conversation manager, exchanging several turns.
3. Student ends the lesson (`TutorService.endLesson`, `tutor_service.dart:352`).
4. Observe: per the code, `endLesson` calls `_enqueueBackgroundTasks` which calls
   `_llmAgent!.enqueuePrepTask(...)` three times (lines 522, 542, 649).
5. In the test suite, run `flutter test test/features/teaching/services/tutor_service_test.dart:endLesson`
   — the `setUp` (lines 552-561) constructs `TutorService` without `llmAgent`, so
   `_enqueueBackgroundTasks` returns at line 515 and no prep task is ever enqueued or asserted.

## Expected per vision vs Actual

- **Expected (§4.1):** ending a lesson defers next-topic lesson prep, adherence check, and
  weak-topic reanalysis to the `IdleExecutor`; a test proves that `endLesson` results in
  three `enqueuePrepTool`/`enqueuePrepTask` calls (one per `feature`/`taskType`:
  `background`, `background`, `lesson_prep`) attributed to the lesson's `subjectId`, and
  that these only run during idle/away time under the CPU/quiet-hours/budget gates.
- **Actual:** the deferral is wired in production but the `TutorService` tests construct the
  service with no `llmAgent`, so `_enqueueBackgroundTasks` is a no-op under test; no assertion
  exists that `endLesson` enqueues the three off-period prep tasks. Only the lower-layer
  `AgentLoop`/`LlmAgent`/`IdleExecutor` deferral is tested.

## Code analysis

```
lib/features/teaching/services/tutor_service.dart:352
  Future<void> endLesson() async {
    if (_currentManager == null) return;
    ...
    await _updateLessonRecord(session);
    _enqueueBackgroundTasks(session);          // ← §4.1 live→off-period handoff, never asserted
    ...

lib/features/teaching/services/tutor_service.dart:514-519
  void _enqueueBackgroundTasks(TutorSession session) {
    if (_llmAgent == null) return;             // ← short-circuits in tests (llmAgent never set)
    _enqueueAdherenceCheck(session.studentId); // → enqueuePrepTask(... 'background')
    _enqueueWeakTopicAnalysis(session.studentId);
    _enqueueNextTopicPrep(session);            // → enqueuePrepTask(... 'lesson_prep', subjectId)
  }

lib/features/teaching/services/tutor_service.dart:522  _llmAgent!.enqueuePrepTask('Post-lesson adherence update', ...)
lib/features/teaching/services/tutor_service.dart:542  _llmAgent!.enqueuePrepTask('Post-lesson weak topic reanalysis', ...)
lib/features/teaching/services/tutor_service.dart:649  _llmAgent!.enqueuePrepTask('Next topic lesson prep', ..., subjectId: session.subjectId)

lib/core/services/llm_agent/llm_agent.dart:91
  Future<void> enqueuePrepTask(...) => _idleExecutor.enqueuePrepTool(...);

lib/core/services/llm_agent/idle_executor.dart:240-255
  // budget gate consulted BEFORE creating the parent LlmTask — defers over-budget prep

test/features/teaching/services/tutor_service_test.dart:552-561
  tutorService = TutorService(                          // ← NO llmAgent arg
    database: database,
    llmService: llmService,
    masteryService: masteryService,
    spacedRepetitionService: srService,
    modelId: 'test-model',
    exerciseEvaluator: exerciseEvaluator,
    conversationRepository: conversationRepo,
    planOrchestrator: FakePlanAdherenceOrchestrator(),
  );

test/features/teaching/services/tutor_service_test.dart:1088
  group('endLesson', () { ... });                       // ← 8 tests, none assert enqueuePrepTask
```

## Solidification criteria

A student completes a tutoring lesson and ends it; a test proves the three off-period prep
tasks (adherence, weak-topic reanalysis, next-topic lesson prep) are enqueued onto the
`IdleExecutor` with the correct `feature`/`taskType` (`background`/`background`/`lesson_prep`)
and `subjectId`, and that they are **deferred** (queued, not executed synchronously) under
CPU pressure / quiet hours / budget exhaustion — resuming when conditions clear.

Concretely:
1. Add a `TutorService` test (in `tutor_service_test.dart`) that constructs the service **with**
   an `llmAgent` backed by a `FakeIdleExecutor` (reuse the
   `FakeIdleExecutor extends IdleExecutor` capturing `enqueuePrepTool` calls — mirror
   `llm_agent_test.dart:67-95`), starts a lesson, then calls `endLesson()`, and asserts
   `enqueuePrepTool` was called 3 times with `taskType` in
   `{background, background, lesson_prep}` and `subjectId == session.subjectId`.
2. Extend that test (or add a variant) to assert the enqueued tasks **remain queued**
   (not run) when the `FakeIdleExecutor` reports `canRunHeavyPrepNow == false` / quiet
   hours / budget exhausted, and **run** once the fake reports healthy — reusing the
   `canRunHeavyPrepNowValue` toggle pattern from `idle_executor_test.dart`.
3. Keep the existing direct-`generateNextTopicLesson` tests intact (they cover the
   `PrepTool` execution path); do not conflate with the deferral/orchestration assertion.
