# Basic subject-level practice mode bypasses adaptive ReadinessScorer question ordering

Status: claimed by vision-solidifier at 2026-10-16T11:05:18Z
## Vision ref

`docs/vision_next_term.md` §2.4 (Adaptive question ordering):
> "Every practice session surfaces questions through `ReadinessScorer.scoreQuestions`,
> ordering pending items by mastery-gapped readiness so the student meets each concept
> just before forgetting. All practice entry points (topic, weak-areas, at-risk, subject)
> delegate to the scorer before navigating to `PracticeSessionScreen`."

`agent_must_read.md` (adaptive learning loop):
> "Order the next-basket of questions by readiness score, not by shuffle."

## Closeness: DRIFTING

Three of the four practice entry points in `practice_screen.dart` call
`readinessScorerProvider` and pass an `orderedQuestionIds` list into
`PracticeSessionArgs`, which `_loadQuestions` honours via `_loadOrderedQuestions`.
The **basic subject-level** "Practice" button — the default journey a student taps from
the practice hub — goes a different path: `_startPractice` builds a `PracticeSessionArgs`
with only `subjectId` (no `orderedQuestionIds`), so `_loadQuestions` falls into its
catch-all "Subject practice" branch and **shuffles questions randomly** without ever
calling `ReadinessScorer.scoreQuestions`.

The adaptive ordering machinery exists and is wired (`readinessScorerProvider`,
`ReadinessScorer.scoreQuestions`), but the most common entry point does not use it,
so basic practice delivers a non-adaptive, random question set.

## Severity

Medium — the student's default practice journey ignores adaptive mastery ordering, so
the "meet each concept just before forgetting" thesis is not applied on the path most
students actually take. Topic, weak-areas, and at-risk modes are adaptive, but subject
mode is treated as if it were an unscoped shuffle.

## Affected area

`lib/features/practice/presentation/screens/practice_screen.dart` — `_startPractice`
(line 285): navigates with only `subjectId`, no scorer call.

`lib/features/practice/presentation/screens/practice_session_screen.dart` —
`_loadQuestions` (lines 135–176): the `orderedQuestionIds == null && !isSpacedRepetition`
branch (lines 148–168) does `List<Question>.from(filteredQuestions)..shuffle()` and
never calls `ReadinessScorer.scoreQuestions`.

Contrast with the adaptive entry points in the same screen file:
- `_startTopicPractice` (lines 367–368): `scorer.scoreQuestions(topicQuestions)`.
- `_launchWeakAreasForSubject` (lines 449–450): `scorer.scoreQuestions(weakQuestions)`.
- `_startAtRiskPractice` (lines 564–565): `scorer.scoreQuestions(atRiskQuestions)`.

`lib/features/practice/services/readiness_scorer.dart` — `scoreQuestions`
(lines 116–152) exists and is functional.

`lib/features/practice/providers/practice_providers.dart` — `readinessScorerProvider`
(lines 94–101) is wired.

## Student impact

A student taps the main "Practice" button on a subject (e.g. Biology). Instead of
receiving questions ordered by readiness (so they revisit items nearing forgetting and
build on mastered foundations), they get a random subset. For subjects with many topics,
this skips the adaptive scheduling the rest of the feature set promises, weakening the
spaced/ready-based practice thesis on the default journey.

## Steps to reproduce

1. From the practice hub, tap the basic "Practice" action for a subject that has
   sufficient mastery data.
2. Observe the entry path: `PracticeScreen._startPractice` (line 285) builds
   `PracticeSessionArgs(subjectId: subject.id)` with no `orderedQuestionIds`.
3. In `PracticeSessionScreen._loadQuestions`, the `orderedQuestionIds == null` and
   `isSpacedRepetition == false` branch (lines 148–168) runs: questions are fetched,
   optionally filtered by `topicId` (null in this path), then
   `List<Question>.from(filteredQuestions)..shuffle()`.
4. `ReadinessScorer.scoreQuestions` is never invoked — confirm by breakpoint or by
   comparing to `_startTopicPractice`, which calls the scorer at line 368.

## Expected per vision vs Actual

- **Expected:** `_startPractice` (or the loading path in `PracticeSessionScreen`) calls
  `readinessScorerProvider` → `scoreQuestions(...)` over the subject's questions and
  passes `orderedQuestionIds` into `PracticeSessionArgs`, so `_loadQuestions` routes to
  `_loadOrderedQuestions` instead of shuffling.
- **Actual:** `_startPractice` navigates with only `subjectId`; `_loadQuestions` shuffles
  and loads without scoring. The scorer is bypassed on the default subject practice path.

## Code analysis

- `lib/features/practice/presentation/screens/practice_screen.dart:285-293` —
  `_startPractice` builds `PracticeSessionArgs(subjectId: subject.id)` and navigates;
  no `readinessScorerProvider` read, no `scoreQuestions` call.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:148-168` —
  subject-practice catch-all branch: `final shuffled = List<Question>.from(filteredQuestions)..shuffle();`
  (line 165), then `_questions = shuffled.take(count).toList()` (line 168). No scorer.
- `lib/features/practice/services/readiness_scorer.dart:116-152` — `scoreQuestions`
  exists and is used by the other three modes; reusable here.
- `lib/features/practice/providers/practice_providers.dart:94-101` —
  `readinessScorerProvider` already exposes `ReadinessScorer`.
- `_startTopicPractice` (line 367), `_launchWeakAreasForSubject` (line 449), and
  `_startAtRiskPractice` (line 564) all demonstrate the intended pattern; subject mode
  is the lone outlier.

## Solidification criteria

A test asserting that the basic subject "Practice" entry point produces a readiness-ordered
question list: invoking `_startPractice` (or the `_loadQuestions` subject branch) results
in `ReadinessScorer.scoreQuestions` being called with the subject's questions and the
resulting `PracticeSessionArgs` carrying non-null `orderedQuestionIds`. A behavioral
test on `PracticeSessionScreen` should confirm the subject branch uses the scored order
rather than `..shuffle()` when `readinessScorerProvider` is overridden.
