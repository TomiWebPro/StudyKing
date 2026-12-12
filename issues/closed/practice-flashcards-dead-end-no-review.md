# Generated Flashcards Are a Dead End — Nothing Generates Them and No Screen Reviews Them
Status: claimed by opencode-vision-solidifier at 2026-11-19T02:14:08Z
**Vision ref:** `agent_must_read.md` §9 ("generated learning materials" must be part of the structured knowledge system and "correctness, consistency, and usefulness should be continuously validated and improved") and §86–87 ("Adaptive practice should be a major component … revisit old content intelligently … optimize for retention and mastery"). `vision_next_term.md` §4.1 (off-period prep produces durable artefacts: "lessons, blocks, variants, and knowledge") and §4.2 (students must be able to steer where tokens go — spending tokens on artefacts nobody can open violates it).

**Closeness:** FRAGILE — an entire flashcard learning loop exists in `lib/features/flashcards/` (model, Hive adapters, repository, LLM generator, SM-2 review service, three opened boxes, 8 test files) and the ingestion pipeline has a dedicated `generatingFlashcards` stage that persists generated ids onto the `Source`. But the loop is unreachable from the product:
- No production caller passes `generateFlashcards: true`, and the parameter defaults to `false` (`content_pipeline.dart:195`), so no flashcard is ever created from the upload or bulk path.
- There is no route (`app_router.dart:35-58`) and no screen anywhere in `lib/features/flashcards/` (only `data/`, `providers/`, `services/`).
- `flashcardReviewServiceProvider` (`flashcard_providers.dart:32`) and `FlashcardReviewService.getDueFlashcards/recordReview` have zero production references, so even hand-created cards can never be reviewed.
We are paying for a parallel knowledge system (adapters registered at boot, boxes opened at `hive_initializer.dart:64-66`, `Source.generatedFlashcardIds` persisted) whose output no student can ever see.

**Severity:** major

**Affected area:** Ingestion upload/bulk paths (`lib/features/ingestion/`), flashcards feature (`lib/features/flashcards/`), routes/navigation (`lib/core/routes/app_router.dart`, dashboard).

**Description:** The flashcards subsystem is fully implemented but orphaned. `ContentPipeline.processFullPipeline()` supports `generateFlashcards`, calls `FlashcardGenerator.generateFlashcards`, saves the returned cards through `FlashcardRepository`, and stores their ids on the `Source` (`content_pipeline.dart:532-551`) — but every caller omits the flag, so the branch is dead. The student-facing half is missing entirely: no route, no screen, no dashboard entry, and the SM-2 review service is never read. Study-guide and concept-map generators in the same feature have no caller either, so the whole "generated learning materials" surface is invisible.

**Student impact:** A student uploads a textbook chapter expecting the promised generated learning material. Questions and (optionally) lessons appear, but no flashcards are produced — and had they been produced, there is nowhere to open or review them. The student cannot do the high-value "flip card → grade recall → next review scheduled by SM-2" loop that the adaptive-practice thesis depends on, and any tokens spent on flashcard generation would buy an artefact that is silently unreachable.

**Steps to reproduce (student journey):**
1. Open **Upload**, pick a PDF chapter, choose a subject/topic, and enable the generation options that are shown (questions / lesson).
2. Wait for processing to complete and open the **Content Library → source detail**.
3. Look for any "flashcards" entry, count, or review action — there is none; the dashboard's "Due for Review" card counts only questions (`dashboard_data_providers.dart:243-274`).
4. Search the app (dashboard nav, mentor, practice) for a flashcards screen or route — none exists.

**Expected per vision vs Actual in code:**
- Expected: with generation enabled, processing creates flashcards that are linked to the source/topic/subject; a student-facing review surface shows due cards, reveals the answer, accepts a recall grade, and persists the next SM-2 review date; the due count is visible from the dashboard.
- Actual: `processFullPipeline(..., generateFlashcards: false)` at every call site (`upload_screen.dart:493-503`, `bulk_ingestion_service.dart:428-441`), no `AppRoutes` entry, no widget in `lib/features/flashcards/presentation/` (directory absent), and `flashcardReviewServiceProvider` never read outside tests.

**Code analysis (file:line):**
- `lib/features/ingestion/services/content_pipeline.dart:195` — `generateFlashcards = false` default; `:532-551` — generation + persistence branch that no caller reaches.
- `lib/features/ingestion/presentation/upload_screen.dart:493-503` — upload call passes only `generateQuestions`/`generateLessons`.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:428-441` — bulk call likewise omits `generateFlashcards`; `BulkIngestionJob` (`:64-105`) has no flag.
- `lib/features/flashcards/providers/flashcard_providers.dart:32-35` — `flashcardReviewServiceProvider` registered but unreferenced in `lib/` outside itself.
- `lib/features/flashcards/services/flashcard_review_service.dart:19,47,86` — due-list/SM-2 review API exists with no caller.
- `lib/core/routes/app_router.dart:35-58` — no flashcards route; `lib/features/flashcards/` — no `presentation/` directory.
- `lib/core/data/models/source_model.dart:70` — `generatedFlashcardIds` is persisted but never populated in production.
- `lib/core/data/hive_initializer.dart:64-66` — flashcard/study-guide/concept-map boxes are opened at boot for a feature with no UI.

**Solidification criteria (student terms):**
1. After an upload with flashcard generation enabled, the student can open a **Flashcards** screen and flip through the cards generated from that material; the source/topic/subject link is preserved.
2. Grading recall (Again / Hard / Good / Easy) persists through `FlashcardReviewService` → `SpacedRepetitionEngine`, and the card's next review date advances, so it disappears from the due list until due again.
3. The dashboard exposes the due-flashcard count and navigates to the review screen, so generated material is discoverable instead of invisible.
4. The review screen handles loading, empty ("no cards due"), and save-failure states without crashing, and a failed save never advances the card as if it succeeded.
5. Widget test for the review screen (flip, grade, advance, empty state, save failure) and a behavioural provider test for the due-count provider (`flutter analyze` clean, affected `flutter test` green).
