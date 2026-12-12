# Mentor does not know how the last class went — lesson recaps never reach the mentor context

Status: claimed by solidifier@local at 2026-11-14T02:12:34Z
## Vision ref

`agent_must_read.md` §Teaching Mode — "keep a record of how the class went";
§Assistance / Mentor Mode — "This assistant should feel like a persistent
mentor that understands the student's history, habits, preferences, and
academic goals", plus "helping decide what to study next", "accountability",
and "discussing workload".
`docs/vision_next_term.md` §3.1 — "List context the LLM *needed* (… lesson
history? …) vs what `AgentLoop` system prompt actually injects (gap →
context-enrichment issue)".

## Closeness

**FRAGILE.** The record exists and is persisted: end-of-lesson recap with
`struggles`, `homework`, `topicsCovered`, `summary`, and accuracy is generated
at `TutorService.endLesson()` and stored via `LessonRecapRepository`. But the
only reader is `lesson_detail_screen.dart`. The mentor's system prompt —
assembled by `MentorContextBuilder.buildContextPrompt()` — injects mastery,
readiness, mistakes, adherence, study time, sources, device state, wellbeing,
and streaks, but never the recap. So the persistent companion layer starts
every off-period conversation blind to what happened in the most recent lesson:
it cannot follow up on assigned homework, revisit a stated struggle, or answer
"how did my last class go?" without the LLM guessing that it should call
`get_lesson_history` (which returns `tutorNotes` but not the structured
`struggles`/`homework` fields).

## Severity

MAJOR — the vision's central off-period promise (persistent mentor who
understands the student's history) is starved of the single most lesson-specific
piece of history the app already computes.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart`
- `lib/features/mentor/services/mentor_service.dart` (wiring)
- `lib/features/mentor/providers/mentor_providers.dart` (wiring)
- `lib/features/teaching/data/repositories/lesson_recap_repository.dart` (source)

## Description

`LessonRecapModel` is produced and persisted but is never consumed by the
mentor. The mentor context builder has no `LessonRecapRepository` dependency,
so the recap is effectively write-only outside the lesson-detail screen.

## Student impact

Student finishes a lesson on photosynthesis where the tutor recorded "struggled
with light-dependent reactions" and homework "read Chapter 4 and try questions
1–5". The next evening the student opens the mentor and asks "what should I do
tonight?". The mentor answers from weak-topic/mastery data only; it never says
"I remember last class you struggled with the light-dependent reactions — how
did Chapter 4 go?". The student must remember the homework themselves, and the
mentor's accountability promise is broken at the exact moment it matters.

## Steps to reproduce

1. Create a subject/topic and start a tutor lesson; end the lesson so a recap is
   generated and stored (`LessonRecapModel` with non-empty `struggles` and
   `homework`).
2. Open Mentor and send "How did my last class go? What was my homework?".
3. Observe the mentor caveat/generic answer: the recap (struggles, homework,
   topics covered) is not in the system prompt. Only if the model happens to
   call `get_lesson_history` does it see a free-text `tutorNotes` summary — the
   structured recap fields are unavailable to it either way.

## Expected per vision vs actual in code

- Expected: the most recent lesson recap(s) are part of the mentor's context so
  it can follow up on struggles/homework proactively and personalise "what to
  study next".
- Actual: `MentorContextBuilder` has no recap dependency
  (`mentor_context_builder.dart:92-118`), `buildContextPrompt` never reads
  `LessonRecapRepository` (`mentor_context_builder.dart:136-461`), and
  `MentorService` never passes a recap repository (`mentor_service.dart:114-131`,
  `mentor_providers.dart:70-90`). `LessonRecapRepository.getStudentRecaps` is
  called only from `lesson_recap_service.dart:220` (and the service only from
  `lesson_detail_screen.dart:60`).

## Code analysis (file:line)

- `lib/features/teaching/services/tutor_service.dart:495` — recap generated at
  lesson end.
- `lib/features/teaching/data/repositories/lesson_recap_repository.dart:47` —
  `getStudentRecaps(studentId)` already returns recaps newest-first; no new
  query needed.
- `lib/features/mentor/services/mentor_context_builder.dart:287-301` — upcoming
  lessons / weak topics blocks, no recap block.
- `lib/features/mentor/services/tools/get_lesson_history_tool.dart:130` — only
  `tutorNotes`, not `struggles`/`homework`.

## Solidification criteria

- When a student has ≥1 stored recap, the mentor system prompt includes a
  bounded "Recent lesson recaps" block (newest first, max 2) with topic title,
  accuracy, at most 3 struggles, and at most 2 homework items, in en-invariant
  prompt text.
- No recap / repository failure / empty box leaves the prompt unchanged
  (best-effort, no `throw`, log at `w`).
- Unit tests in `test/features/mentor/services/mentor_context_builder_test.dart`
  prove: recaps appear; the block is bounded; missing repo and failing repo
  degrade silently.
- `flutter analyze` clean; affected tests pass.
