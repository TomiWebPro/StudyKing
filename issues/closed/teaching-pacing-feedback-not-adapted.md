# Tutor ignores explicit pacing feedback ("this is too fast") during a lesson

Status: claimed by opencode-vision-solidifier at 2026-11-05T02:25:11Z
## Vision ref
`agent_must_read.md` §28-45 ("Teaching mode should be conversational… interrupt
explanations, request clarification… adapt explanations to student
understanding") and `agent_must_read.md` §65 ("adjusting study pacing"); traced
through `dry-run-test/scenario_teacher_feedback_loop.md` Step 1.

## Closeness
**FRAGILE.** The tutor does adapt its pace, but only from exercise-answer
correctness: `adaptivePace` moves in `_evaluateExerciseResponse` and the
manual `recordCorrect/IncorrectAnswer` helpers. A student who explicitly says
"this is too fast" or "can we go faster" mid-explanation gets no immediate
adaptation and no directive telling the tutor to honour the request. The
scenario audit already marks this step `PARTIAL`; the capability works for
inferred pace but not for the student's own spoken feedback, which is the
most direct signal the vision names.

## Severity
Medium — the student can explicitly ask the tutor to slow down and the lesson
continues at the same pace, eroding trust and comprehension.

## Affected area
Teaching / Tutor Mode —
`lib/features/teaching/services/conversation_manager.dart` (`sendMessage`,
`_updateConfusionSignal`), `lib/features/teaching/services/prompts/prompts.dart`
(`tutorMessage`).

## Description
`ConversationManager.sendMessage` detects free-text confusion signals but has
no pacing-feedback detector. `adaptivePace` only changes on exercise evaluation
(and manual record calls), so an explicit "too fast"/"slow down" request during
a teaching turn is ignored. The prompt's `paceContext` is derived solely from
the current `adaptivePace` value, so unless the numeric value already crosses
`< 0.8`, the tutor receives no instruction to slow down. If the pace is already
at the `0.5` floor, a repeated request produces no change at all.

## Student impact
A student who says "this is too fast, please slow down" sees the same dense
explanation continue. The tutor does not acknowledge the request or reduce the
amount of new material per reply, so the student must interrupt repeatedly or
give up. The opposite case ("I already know this, go faster") also leaves the
lesson plodding.

## Steps to reproduce
1. Start a teaching lesson (any provider, fake or real) and send a teaching turn.
2. When the tutor replies, send `"This is too fast, please slow down"`.
3. Inspect the next tutor prompt / `adaptivePace`.
4. Repeat with `"Can we go faster? This is too slow"`.

**Expected per vision vs Actual in code**

- **Expected:** the tutor acknowledges the pacing request, reduces/increases the
  amount of material per reply, and checks understanding (slower) or skips
  redundant recap (faster). The student's explicit request should move
  `adaptivePace` regardless of exercise correctness.
- **Actual:** no pacing keywords are recognised; `adaptivePace` stays at its
  current value; the prompt contains only the generic pace context derived from
  that unchanged value.

## Code analysis (file:line)
- `lib/features/teaching/services/conversation_manager.dart:328-344` —
  `sendMessage` calls `_updateConfusionSignal` and builds the tutor prompt from
  `adaptivePace`; no pacing-feedback detection.
- `lib/features/teaching/services/conversation_manager.dart:544-555` —
  `adaptivePace` changes only from `_evaluateExerciseResponse` correctness.
- `lib/features/teaching/services/conversation_manager.dart:678-690` —
  manual record helpers are the only other pace mutation sites.
- `lib/features/teaching/services/conversation_manager.dart:643-660` —
  free-text detector handles confusion keywords only.
- `lib/features/teaching/services/prompts/prompts.dart:64-68` — prompt pace
  context is a pure function of `adaptivePace`, so it cannot react to a
  one-turn explicit request when the numeric value is already mid-range or
  clamped.
- `dry-run-test/scenario_teacher_feedback_loop.md:16` — Step 1 is already
  audited as `PARTIAL` ("feedbackContext … not populated from student
  utterances 'too fast/slow'").

## Solidification criteria
- Saying "this is too fast" / "slow down" (EN + ES) during a teaching turn
  immediately lowers `adaptivePace` and injects a one-turn pacing directive
  into the tutor system prompt telling the tutor to acknowledge the request,
  reduce material per reply, and check understanding.
- Saying "too slow" / "go faster" (EN + ES) raises `adaptivePace` and injects
  the corresponding accelerate directive (skip redundant recap, keep
  correctness).
- The directive is transient (only the turn immediately following the request)
  and applies even when `adaptivePace` is already clamped at 0.5/1.5.
- Unit tests in `test/features/teaching/services/conversation_manager_test.dart`
  assert both directions and the transient directive; prompt-level coverage in
  `test/features/teaching/services/prompts/prompts_test.dart` asserts the
  directive text is appended to the system prompt.
- `flutter analyze` clean; affected tests pass.
