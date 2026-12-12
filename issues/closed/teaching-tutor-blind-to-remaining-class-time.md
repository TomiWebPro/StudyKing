# Teaching tutor is blind to remaining class time, so it cannot honour the requested class hour

Status: claimed by vision-solidifier at 2026-11-24T02:12:44Z
## Vision ref

`agent_must_read.md` §32-47 (Teaching Mode): the AI tutor should "respect the
requested class hour" while teaching interactively, adapting explanations and
assigning exercises/homework. `agent_must_read.md` §100: "Lesson time and
duration can be dynamically specified by the student."

## Closeness

**FRAGILE.** Duration selection works and the UI counts down, but the tutor
model never learns how much of the class has elapsed. Every live turn is built
without a remaining-minutes value (`prompts.dart:58-125`), so the model cannot
pace an explanation, an exercise, or the closing summary to the requested hour.
The only time enforcement is a screen timer that force-switches the phase to
`closing` *after* the hour is already over (`tutor_screen.dart:159-165`). The
student can therefore sit through a lesson that front-loads theory, runs out of
time before planned practice/homework, then gets an abrupt wrap-up — or a 20
minute request that is taught like a 90 minute class. We are drifting from the
explicit "respect the class hour" promise.

## Severity

MAJOR — the requested duration is a core teaching interaction guarantee; a
student who books 20 minutes still receives a tutor that behaves as if time is
unbounded, so exercises and recap are routinely squeezed out.

## Affected area

`lib/features/teaching/services/conversation_manager.dart`,
`lib/features/teaching/services/prompts/prompts.dart`,
`lib/features/teaching/services/tutor_service.dart`
(`lib/features/teaching/presentation/tutor_screen.dart` already knows elapsed
time but only uses it for the progress bar/timer).

## Description

`ConversationManager` records `sessionStartTime` (`:89`, `:195`) and the screen
keeps `_elapsedMinutes` for the progress bar (`tutor_screen.dart:851`), but the
tutor prompt has no time-budget input. `tutorMessage(...)` accepts subject,
topic, pace, phase, mastery, lesson plan and pacing feedback — not remaining
minutes. The tutor can read a pre-built lesson plan but that note contains only
block type/content (`lesson_plan_context_builder.dart:33-56`), no durations or
clock position. The screen signals `transitionToClosing()` only when
`_elapsedMinutes >= widget.durationMinutes` (`tutor_screen.dart:162-164`), i.e.
after the class hour has elapsed, and `closingContext` is a bare "Wrap up the
lesson. Summarize key points." Nothing tells the tutor to finish the current
objective, move to practice, or hand off cleanly *inside* the budget.

## Steps to reproduce

1. Start a lesson with a short requested duration (e.g. 15 minutes) from the
   lesson/tutor entry point.
2. Ask the tutor to explain a broad topic ("explain acids and bases") and let
   it teach for 10 minutes.
3. Observe: the tutor keeps introducing new sub-concepts and planned exercises
   are not reached; at minute 15 the screen flips to `closing` and the tutor
   abruptly summarises without having delivered the lesson's practice.
4. Compare with the lesson plan block list: exercises/homework blocks are still
   untouched even though the requested hour is nearly over.

## Expected per vision vs Actual in code

**Expected:** on every live turn the tutor knows `remainingMinutes` of the
student-requested duration and is instructed to pace to it — prioritising the
core objective and planned practice as time shrinks, and consolidating instead
of opening new material when only a few minutes remain.

**Actual:**
- No remaining-time value reaches the prompt: `tutorMessage` signature
  (`prompts.dart:58-69`) and its system-prompt assembly (`:98-125`).
- `ConversationManager.sendMessage` builds the prompt without elapsed/remaining
  data (`conversation_manager.dart:400-412`); only `sessionStartTime` is stored.
- `TutorService.startLesson` passes `actualDuration` to `TutorSession` but not to
  `ConversationManager` (`tutor_service.dart:264-313`).
- Time is enforced only post-hoc by the UI timer
  (`tutor_screen.dart:159-165`), and the lesson progress bar
  (`lesson_progress_bar.dart:18-32`) is student-facing only.

## Solidification criteria

In student terms:

- A lesson requested for N minutes tells the tutor, on each turn, how many
  minutes remain out of N, and the tutor's reply is paced accordingly.
- When ≤5 minutes remain the tutor stops opening new material, consolidates,
  assigns a short practice/homework item and begins wrapping up.
- When the budget is exhausted the tutor's reply explicitly closes the lesson
  instead of continuing as if time were unbounded.
- The behaviour is proven by unit tests on the prompt builder (bucket directives)
  and on `ConversationManager` (remaining minutes derived from the injected
  `Clock` appear in the live system prompt), with no UI change required.
