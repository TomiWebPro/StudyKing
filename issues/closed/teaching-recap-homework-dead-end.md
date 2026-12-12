# Teaching recap homework is a dead end — no practice action after class

Status: claimed by vision-solidifier at 2026-11-29T14:17:22Z
## Vision ref

`agent_must_read.md` §Teaching Mode — the AI tutor should "assign exercises and
homework during and after class" and "keep a record of how the class went";
§Adaptive practice — the system should "continuously test understanding, focus
on weak areas, revisit old content intelligently". `docs/vision_next_term.md`
§0 thesis: the win is what happens during off-periods, not only in the live
lesson.

## Closeness

**DRIFTING.** The class record is generated and surfaced, and in-session
practice exists, but the artefact the tutor hands the student *after* class
(the recap's "Homework & practice" list) is inert text. The student can read
what to do but cannot act on it, so the off-period half of the teaching loop
depends on the student manually re-discovering the topic in the practice
screen. That is the opposite of "prepared, personalised next step already
built".

## Severity

MAJOR — breaks the daily loop for every student who attends a lesson.

## Affected area

- `lib/features/lessons/presentation/lesson_detail_screen.dart`
- `lib/l10n/app_en.arb`, `lib/l10n/app_es.arb` (new CTA string)

## Description

`LessonRecapModel` carries `homework` (list of strings) and `struggles`, and
`lesson_detail_screen.dart` renders them in `_LessonRecapCard`. The card is a
pure `StatelessWidget` with no callbacks: there is no button, no navigation,
no way to turn an assigned homework item into practice. The only path to
practice is the end-of-lesson summary dialog inside `tutor_screen.dart`
(`_navigateToLessonBlocksPractice`), which is gone as soon as the student
leaves the lesson.

## Student impact

Student finishes "Linear equations", the tutor assigns "practice set 3". Next
evening they open Lessons → that lesson to do the homework. They see
"Homework & practice: practice set 3" and nothing else. To actually practise
they must back out, find the practice screen, guess the subject and topic, and
start a generic session — or skip it. Homework assigned by the tutor is
effectively not assigned.

## Steps to reproduce

1. Complete a tutoring lesson on topic `t1` of subject `s1` so a recap with at
   least one homework item is stored.
2. Open Lessons → that lesson (`LessonDetailScreen`).
3. Scroll to the "How the class went" recap card.
4. Try to start the assigned homework.

## Expected per vision vs Actual in code

- Expected: the recap offers a direct, topic-scoped practice action ("Practise
  this topic") so the assigned homework is one tap away and lands in the
  adaptive practice loop.
- Actual: `_LessonRecapCard` only prints `l10n.recapHomework` items
  (`lesson_detail_screen.dart:446`); no action exists anywhere in the screen.

## Code analysis (file:line)

- `lib/features/lessons/presentation/lesson_detail_screen.dart:338` — recap card
  constructed with `recap` only.
- `lib/features/lessons/presentation/lesson_detail_screen.dart:374-452` —
  `_LessonRecapCard` is display-only.
- `lib/features/lessons/presentation/lesson_detail_screen.dart:446` — homework
  rendered as text with no affordance.
- `lib/features/teaching/presentation/tutor_screen.dart:686-698` — the working
  topic-scoped practice pattern (`PracticeSessionArgs(subjectId, topicId,
  isSpacedRepetition: true)`) exists only in-session.
- `lib/core/routes/app_router.dart:63-79` — `PracticeSessionArgs` already
  supports the exact scoping needed.

## Solidification criteria

- The recap card shows a "Practise this topic" action whenever a recap exists.
- Tapping it pushes `AppRoutes.practiceSession` with the lesson's `topicId` and
  the resolved `subjectId` (`args.subjectId` falling back to
  `lesson.subjectId`), `isSpacedRepetition: true` — same semantics as the
  in-session practice button.
- Localised in `en` and `es`; no hardcoded English.
- Widget test proves the button renders on a recap and that tapping it pushes
  the practice route with the correct args.
