# AI-generated lesson validation status is written but never shown or approvable

Status: claimed by vision-solidifier at 2026-11-23T02:12:46Z
## Vision ref

- `agent_must_read.md` §9: "AI-generated content should not be blindly trusted;
  correctness, consistency, and usefulness should be continuously validated and
  improved."
- `docs/vision_next_term.md` §4.1: prep-heavy generation must produce lesson
  pre-generation (blocks, examples, exercises) that live lessons consume.
- `docs/vision_next_term.md` §4.3: "every auto-created artefact is marked
  `ai-generated + validation status` until human/validator approves".

## Closeness

**DRIFTING.** Every AI lesson generator already stamps
`generatedBy: GeneratedBy.ai` + `validationStatus: ValidationStatus.pending`
on the `Lesson` record that live lessons are built from, but nothing ever reads
that field: the lesson list, lesson detail screen, slide deck, and tutor consume
pre-generated lessons with no "unreviewed" marker and no approve action. The
same trust defect that was fixed for **questions**
(`issues/closed/vision-ai-content-validation-unconsumed.md`) still exists for
**lessons**, which are now the primary prep-heavy artefact the next-term vision
tells us to generate off-period. The trust surface is therefore inconsistent:
generated questions are marked/approvable, generated lessons are silently
trusted.

## Severity

**MAJOR** — lessons are the main content a student studies; an unreviewed
AI-generated lesson is presented as fully trusted, and the stored
`pending` status can never reach `approved`. Correctness/validation of the
core learning artefact is cosmetic.

## Affected area

- `lib/features/lessons/data/repositories/lesson_repository.dart`
  (no `pending → approved` transition)
- `lib/features/lessons/presentation/lesson_detail_screen.dart`
  (consumes lesson content with no provenance/validation surface)
- `lib/features/lessons/presentation/widgets/lesson_list_item.dart`
  (lists AI lessons with no "needs review" marker)
- Generators that stamp `pending`:
  `lib/features/lessons/services/lesson_agent_service.dart`,
  `lib/features/lessons/services/slide_deck_generator.dart`

## Description

Student journey: during an off-period the mentor runs `pre_generate_lesson` /
`generate_lesson_blocks` and stores an AI-generated `Lesson` with
`validationStatus: pending`. Later the student opens that topic's lesson list and
the lesson detail screen: the blocks render as normal trusted material, with no
"AI-generated · not yet reviewed" marker and no way to approve the lesson.
There is no repository method that flips the status, and `grep -rn
"validationStatus" lib/features/lessons/presentation` returns nothing, so the
flag can never be consumed or cleared. The student cannot distinguish vetted
content from raw LLM output — the exact failure §4.3 forbids.

## Steps to reproduce

1. Configure a model/API key and let the mentor pre-generate a lesson for a
   topic (`pre_generate_lesson` tool), or start an AI tutor lesson
   (`generateLesson`).
2. Open the topic's lesson list, then open the generated lesson.
3. Observe: no AI/unreviewed marker anywhere, no approve action.
4. Inspect the persisted `Lesson`: `generatedBy == ai`,
   `validationStatus == pending` — and it stays `pending` forever.

## Expected per vision vs Actual in code

**Expected:** an AI-generated lesson is visibly marked as AI-generated and not
yet reviewed, the student can approve it, the approval persists
(`validationStatus: approved`) and the marker disappears; approved lessons are
then trusted material.

**Actual:**
- Generators write `validationStatus: pending`
  (`lesson_agent_service.dart:61-73`, `:355-367`,
  `slide_deck_generator.dart:192-202`, `:466-477`) but no reader exists.
- `LessonRepository` has no `setValidationStatus` equivalent to
  `QuestionRepository.setValidationStatus`
  (`lib/features/questions/data/repositories/question_repository.dart:34-55`).
- `LessonDetailScreen.build` (`lesson_detail_screen.dart:233-262`) renders only
  blocks + recap; the `Lesson`'s `validationStatus`/`generatedBy` are ignored.
- `LessonListItem` (`lesson_list_item.dart:32-47`) shows only block count and
  session status; no provenance/validation chip.

## Code analysis (file:line)

| File | Line | Issue |
|------|------|-------|
| `lib/features/lessons/data/models/lesson_model.dart` | 37-41 | `validationStatus` documented as review gate, but never read |
| `lib/features/lessons/services/lesson_agent_service.dart` | 61-73, 355-367 | writes `pending`; no consumption |
| `lib/features/lessons/services/slide_deck_generator.dart` | 192-202, 466-477 | writes `pending`; no consumption |
| `lib/features/lessons/data/repositories/lesson_repository.dart` | 1-95 | no `setValidationStatus` transition |
| `lib/features/lessons/presentation/lesson_detail_screen.dart` | 233-262 | no provenance/validation surface or approve action |
| `lib/features/lessons/presentation/widgets/lesson_list_item.dart` | 32-47 | no "needs review" chip |
| `lib/features/questions/data/repositories/question_repository.dart` | 34-55 | existing pattern to mirror for lessons |

## Solidification criteria

In student terms:

- An AI-generated, unreviewed lesson is labelled **AI-generated · needs review**
  in the lesson list and on the lesson detail screen.
- The lesson detail screen offers an **Approve** action; approving persists
  `validationStatus: approved` and the unreviewed marker disappears without a
  reload.
- The write path returns `Result<void>` and logs failures (no silent discard).
- Approved lessons show no review marker; the approval survives reload.
- Unit test covers the repository transition (`pending → approved`, not-found
  failure) and widget tests cover the marker + approve flow (separate files per
  `AGENTS.md`).
