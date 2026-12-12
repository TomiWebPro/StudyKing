# No help when stuck in practice — zero pre-submit hint/ask-tutor path, exit loses context
Status: claimed by sk-vision-solidifier at 2026-10-18T08:24:20Z (took over from sk-vision-builder, stale)
## Vision ref

`agent_must_read.md` §42 (guide problem solving rather than simply giving answers) + §16-24 (multiple interaction forms; conversational, interruptible help).

## Closeness: DRIFTING

Answering + post-submit explanation + mistake-redo work; getting unstuck mid-question does not. There is no hint, show-answer, or 1-tap ask-tutor affordance in-session, and no deep link from a stuck question into tutor/focus/quickguide. The only path is submit → read explanation → if still confused, exit through a confirm dialog and find the tutor manually.

## Severity

Major — efficient-practice + help-seeking journey broken at the stuck moment.

## Affected area

- Practice session / exam session help UX

## Description

Grep `hint|ask.*tutor|HintButton` in `practice_session_screen.dart`, `exam_session_screen.dart`, `review_answers_screen.dart` → only markscheme/explanation hits. Help is post-submit only via `PracticeFeedbackWidget` (`practice_feedback_widget.dart:5-62`, wired at `practice_session_screen.dart:878-881`). Create-question FAB (`practice_session_screen.dart:770-774`) is authoring, not help. No tutor/focus/quickguide deep link in session; exit requires `PopScope` confirm (`_onWillPop:622-647`); skip only when `_currentAnswer==null` (`:859-871`). Exam explicitly documents "no hints, sequential" (`docs/features/practice.md:55`) — fine for exam mode, but regular practice inherits the same zero-help shape.

## Student impact

A student who doesn't know a question has 0 pre-answer options and 1 post-answer option (read explanation). If the explanation is missing/unclear: ≥3 taps + context loss to reach help. Efficient practice becomes grinding.

## Steps to reproduce

1. Start any practice session; open a question the student doesn't know.
2. Look for hint / explain-more / ask-tutor — none exists pre-submit.
3. Submit wrong → explanation shown; if still unclear, exit via confirm dialog, manually navigate to tutor, re-describe the question from memory.

## Expected per vision vs Actual

- **Expected:** 1-tap "Explain more / Ask tutor about this question" carrying question + attempt context into teaching mode (guided solving, not answer dump).
- **Actual:** submit-to-see-explanation only; manual exit + re-navigation with context loss.

## Code analysis (file:line)

- `lib/features/practice/presentation/screens/practice_session_screen.dart:878-881,883,770-774,859-871,622-647` feedback wiring, FAB, skip gate, exit confirm.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:477-482`.
- `lib/features/practice/presentation/screens/review_answers_screen.dart:88-111` read-only review.
- `docs/features/practice.md:55` exam no-hints note.

## Solidification criteria

Stuck student reaches tutor/help in 1 tap from the question or feedback card with question + attempt context carried over; widget test proves the handoff preserves questionId and returns to practice afterwards.
