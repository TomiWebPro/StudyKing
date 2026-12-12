# Teaching mode syllabus switch is acknowledged but not reflected in live tutor context
Status: claimed by opencode at 2026-11-07T02:19:21Z
## Vision ref
- `agent_must_read.md` §100: "The system should allow student to learn and track from multiple syllabi simultaneously. Lessons are for one syllabus. Student can dynamically switch syllabi."
- `docs/vision_next_term.md` §2.1 / §3.1: dynamic syllabus switching must actually work in the student journey.

## Closeness
**FRAGILE** — `TutorService.startLesson` now passes `availableSyllabi` and `ConversationManager`/`SyllabusSwitchParser` correctly detect and acknowledge a switch (`_currentSyllabusId/_currentSyllabusTitle` are set and an ack is yielded). However, subsequent live tutor turns still build prompts and exercise evaluations using the *original* `subjectId`/`topicTitle`. The student hears "switched" but the AI tutor continues to be prompted as if still on the original syllabus/topic, so dynamic switching does not actually change what is taught.

## Severity
Major — breaks the promised "dynamically switch syllabi" teaching flow; the UI/ack implies success while behavior does not follow.

## Affected area
- `lib/features/teaching/services/conversation_manager.dart` — `_currentSyllabusId/_currentSyllabusTitle` tracked but never used; `sendMessage` / image/exercise paths pass original `subjectId`/`topicTitle` to `ConversationPromptSet.tutorMessage` and `ExerciseEvaluator.evaluate`.
- `test/features/teaching/services/conversation_manager_*` — missing behavioral coverage that a switch affects live prompt context.

## Description
When a student with multiple syllabi says "switch to Physics" mid-lesson, the parser matches and the manager acknowledges the switch, but the next tutoring prompt is still constructed for the original subject/topic.

## Steps to reproduce (real student journey)
1. Student has Chemistry and Physics syllabi in their plan.
2. Student starts a Chemistry lesson.
3. Student types "switch to Physics syllabus".
4. Manager yields the switch acknowledgment (works).
5. Student asks a follow-up question; the tutor system prompt is still built with the original Chemistry subject/topic (`ConversationManager.sendMessage` → `tutorMessage(subjectId: subjectId, topicTitle: topicTitle)`), so the tutor does not teach Physics.

## Expected per vision vs Actual
- **Expected:** After a dynamic switch, the live tutor context (system prompt/evaluation context) reflects the active syllabus so the tutor can pivot to that syllabus, while the persisted session can still record the original lesson identity as appropriate.
- **Actual:** Only `_currentSyllabusId/_currentSyllabusTitle` change; live prompts/evaluation keep using the original `subjectId`/`topicTitle`.

## Code analysis
- `lib/features/teaching/services/conversation_manager.dart:71-72,263-286,340-343,525-530` — switch state set on ack; `sendMessage` builds `tutorMessage` with original fields; exercise evaluation uses original fields.
- `lib/features/teaching/services/prompts/prompts.dart:58-88` — `tutorSystemPrompt(subjectId, topicTitle)` drives the tutor identity.

## Solidification criteria
- After a successful syllabus switch, subsequent `sendMessage` (and image/evaluation paths where applicable) use the active syllabus title/id as the effective subject context in the tutor prompt, so the LLM is instructed to teach within the switched syllabus.
- Unit/behavioral test in the conversation manager test suite proves: with `availableSyllabi` set, sending a switch message then a teaching message results in the prompt/context reflecting the switched syllabus (not the original). Uses existing fakes/hand-written stubs per AGENTS.md.
- Existing lesson identity/persistence behavior remains intact (no silent schedule/data corruption).
