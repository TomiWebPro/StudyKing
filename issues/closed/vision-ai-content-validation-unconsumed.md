# AI-generated questions are mislabelled "Manual" and their validation status is never consumed

Status: claimed by vision-solidifier at 2026-11-08T02:12:15Z
## Vision ref

`agent_must_read.md` §9: "AI-generated content should not be blindly trusted;
correctness, consistency, and usefulness should be continuously validated and
improved." `docs/vision_next_term.md` §4.3: "every auto-created artefact is
marked `ai-generated + validation status` until human/validator approves."

## Closeness

**DRIFTING.** The data model and every generator already write
`ValidationStatus.pending`, but no code ever reads or transitions that status:
it is decorative. Worse, the Question Bank's existing "AI-generated / Manual"
filter keys off `Question.model`, which no generator ever sets, so every
AI-generated question is presented to the student as **Manual** and the
"AI-generated" filter is always empty. The trust surface contradicts the data.
We are deviating: the app *claims* to distinguish vetted student-authored
questions from unreviewed AI output, but it does not.

## Severity

MAJOR (student can mistake unvetted AI output for their own vetted question and
has no way to review/approve generated material).

## Affected area

`lib/features/questions/` (repository, question bank UI),
`lib/features/ingestion/services/content_pipeline.dart`,
`lib/features/questions/services/question_variant_service.dart`,
`lib/features/practice/presentation/widgets/practice_session_question_card.dart`.

## Description

Student journey: a student uploads their Chemistry notes → the ingestion
pipeline generates 10 questions and stamps them
`validationStatus: ValidationStatus.pending` but leaves `model == null` → the
student opens **Question Bank**, sees all 10 labelled **Manual**, and the
"AI-generated" filter shows nothing. During practice the same unvetted
questions are served with no marker. There is no way to approve a question, so
the status can never leave `pending`. The correctness/trust mandate is
unenforced and invisible.

## Steps to reproduce

1. Upload a text/PDF source in the ingestion screen with question generation on.
2. Open Question Bank.
3. Observe generated questions carry a **Manual** chip; choose the
   "AI-generated" filter → empty list.
4. Start a practice session → the pending AI questions appear as normal
   trusted questions; no review/approve action exists anywhere.

## Expected per vision vs Actual in code

**Expected:** AI-generated questions are visibly marked as AI-generated and
unreviewed, the student can filter for them and approve them, and the approved
status is persisted so they become trusted. Provenance is truthful.

**Actual:**
- Generators never set `Question.model`:
  `lib/features/ingestion/services/content_pipeline.dart:750-771` and `:1039-1059`,
  `lib/features/questions/services/question_variant_service.dart:222-247`.
- Question Bank treats `model == null` as Manual:
  `lib/features/questions/presentation/question_bank_screen.dart:144-147`
  (filter) and `:1409-1412` (card chip).
- `ValidationStatus` has no consumer and no transition: `grep -rn
  "validationStatus" lib --include=*.dart` shows writes in
  `content_pipeline.dart`, `question_variant_service.dart`, `tutor_service.dart`
  and serialization in the adapters only — never a read that affects behaviour.
- No repository method flips `pending → approved`
  (`lib/features/questions/data/repositories/question_repository.dart`).

## Solidification criteria

In student terms:

- An AI-generated question in the Question Bank is labelled as AI-generated and
  as **needs review**, and the "AI-generated" filter returns it.
- The student can approve such a question from the bank; the approval persists
  (`validationStatus: approved`) and survives reload.
- During practice, an unreviewed AI question is visibly marked "AI-generated ·
  not yet reviewed" so it is never silently trusted.
- Manually created questions stay trusted/approved and are never marked for
  review.
