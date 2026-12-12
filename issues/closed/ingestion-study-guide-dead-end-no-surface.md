# Generated study guides are unreachable: ingestion can build them, but no screen ever does

Status: claimed by vision-solidifier-1795831994 at 2026-11-28T02:13:14Z
## Vision ref
`agent_must_read.md` line 9 ("study content, lessons, questions, answers, attempts,
schedules, student performance, and **generated learning materials**") and lines 10-11
("upload large amounts of study materials … The system should intelligently process,
organize, classify, validate, and integrate this material … If needed, more are to be
generated … from online sources or the LLM itself").

## Closeness
**MISSING** — the machinery exists end to end (model, Hive box, repository, LLM
generator, source-link field, unit tests) but nothing in `lib/` ever calls
`StudyGuideGenerator.generateStudyGuide`, so a student can upload a textbook and never
receive or open the condensed study guide the system was designed to produce. This is
the same dead-end class as the already-closed `practice-flashcards-dead-end-no-review`;
flashcards got their review surface, study guides did not.

## Severity
major

## Affected area
Content ingestion → generated learning materials (source detail / study aids)

## Description
`StudyGuideGenerator`, `StudyGuideRepository`, `StudyGuide`, the `study_guides` Hive
box, and `Source.generatedStudyGuideId` are all present and unit-tested, but:

- `grep -rn "generateStudyGuide(" lib/` returns only the method declaration.
- `studyGuideRepoProvider` is read only by `studyGuideGeneratorProvider`, which itself
  is never read by production code.
- `Source.generatedStudyGuideId` is never written anywhere in `lib/` (only declared,
  serialized, and copied).
- `SourceDetailScreen` shows summary, extracted text, figures, chunks, and generated
  questions — no study guide section and no generate action.

The `flashcard-and-study-aid-generation-system` issue (closed) explicitly asked for a
"Study Aids" section on source detail covering the study guide; only flashcards got a
student-facing surface.

## Student impact
A student uploads a 200-page PDF, gets questions and flashcards, and still has to
re-read the whole text to revise. The one artefact built for fast exam revision
(key concepts, formulas, key terms, common mistakes) is generated nowhere and, even if
it were, cannot be seen. The platform silently under-delivers on "generated learning
materials" and wastes the prep-token investment the vision says should dominate.

## Steps to reproduce (real student journey)
1. Open Content Library → upload a PDF with extractable text and wait for processing to
   complete.
2. Open the source detail screen for that PDF.
3. Look for a study guide: none is shown, and there is no action to create one.
4. Even calling the generator from a test persists a `StudyGuide` into the
   `study_guides` box that no route can display.

## Expected per vision vs Actual in code
- Expected: after ingestion (or on demand from the source), the student can open a
  condensed, persisted study guide tied to that source/topic, regenerated when content
  changes.
- Actual: generation never runs; the `study_guides` box is written only by unit tests;
  `Source.generatedStudyGuideId` stays empty forever.

## Code analysis (file:line)
- `lib/features/flashcards/services/study_guide_generator.dart:19` — `generateStudyGuide`
  exists with prompt, persistence, `Result<StudyGuide>`, metered `feature:
  'study_guide_generation'`; no production caller.
- `lib/features/flashcards/providers/flashcard_providers.dart:49-53` —
  `studyGuideGeneratorProvider` is never read outside its own file.
- `lib/features/flashcards/data/repositories/study_guide_repository.dart:25` —
  `getBySource` exists but is never called in `lib/`.
- `lib/core/data/models/source_model.dart:73,119,261` — `generatedStudyGuideId` is
  declared/serialized/copied but never assigned in production.
- `lib/features/ingestion/presentation/source_detail_screen.dart:484-495` — summary
  section is the natural anchor; no study-guide section follows.
- `lib/features/ingestion/services/content_pipeline.dart:546` — flashcards are linked
  back to the source (`generatedFlashcardIds`); study guides have no equivalent link.

## Solidification criteria
In student terms, done means:
1. On a processed source with extracted text, the source detail screen shows a
   **Study Guide** section.
2. Tapping **Generate study guide** produces a guide through the existing
   `StudyGuideGenerator` (model resolved via `modelRouter`, locale-aware prompt),
   persists it, links `Source.generatedStudyGuideId`, and renders the guide content in
   place without leaving the screen.
3. Reopening the source later shows the persisted guide immediately (no regeneration
   needed); repeated generation is offered as "Regenerate".
4. Empty extracted text or LLM failure shows a clear localized message and never
   crashes or leaves a spinner stuck.
5. Widget tests cover: existing guide renders, generate happy path persists + links the
   source, empty-text guard, failure guard. `flutter analyze` clean and affected tests
   pass.
