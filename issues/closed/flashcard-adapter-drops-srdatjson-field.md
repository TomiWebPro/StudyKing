# Flashcard Hive adapter silently drops `srDataJson` — flashcard SR state is never persisted

**Severity:** high
**Affected area:** Flashcards — `lib/features/flashcards/data/adapters/flashcard_adapters.dart`, `lib/features/flashcards/data/models/flashcard_model.dart`, `lib/features/flashcards/services/flashcard_review_service.dart`
**Reported by:** codebase audit

## Description

`Flashcard.srDataJson` (the serialized SM-2 state: repetitions, easeFactor, previousInterval, lastReview) is declared without a `@HiveField` annotation and is neither written nor read by the hand-written `FlashcardAdapter`. Every `Flashcard` saved to the `flashcards` Hive box therefore loses its spaced-repetition data on write, and any previously stored SR state is gone after the next app start.

`FlashcardReviewService.recordReview()` deserializes the current SR state, runs it through `SpacedRepetitionEngine.scheduleReview()`, and saves the updated state back via `srDataJson` — but the adapter discards it, so the next review always starts from a blank `QuestionSRData` (repetitions = 0, easeFactor = 2.5). The flashcard SM-2 schedule can never actually adapt: intervals are recomputed as if every card were being reviewed for the first time.

## Steps to reproduce

1. Review a flashcard through `FlashcardReviewService.recordReview(flashcardId: ..., grade: 4)` (or any future review UI wired to `flashcardReviewServiceProvider`).
2. Observe `nextReview`/`mastery` persist (they are HiveFields 9/10), but re-read the same `Flashcard` from the box (new `FlashcardRepository.get()` call or after app restart).
3. Check `flashcard.srDataJson`.

**Expected vs Actual**

- **Expected:** `srDataJson` round-trips through Hive like the other fields; repetitions/easeFactor accumulate across reviews.
- **Actual:** `srDataJson` is always `null` after the card is re-read from the box; SR data is silently reset to defaults on every save/reload.

## Code analysis

- `lib/features/flashcards/data/models/flashcard_model.dart:38` — `final String? srDataJson;` has **no `@HiveField` annotation** (neighboring `mastery` is `@HiveField(10)`).
- `lib/features/flashcards/data/adapters/flashcard_adapters.dart:11-30` — `FlashcardAdapter.read()` only constructs from `fields[0]`..`fields[10]`; `srDataJson` is never read.
- `lib/features/flashcards/data/adapters/flashcard_adapters.dart:33-57` — `FlashcardAdapter.write()` only writes indices 0..10; `obj.srDataJson` is never written.
- `lib/features/flashcards/services/flashcard_review_service.dart:58,65-72` — `recordReview` writes the serialized SR state into `srDataJson` and saves the card, relying on persistence that the adapter does not provide.
- `lib/features/flashcards/services/flashcard_review_service.dart:100-118` — `_deserializeSrData` therefore always falls back to `const QuestionSRData()` once the card has been through a save/reload cycle.
- `lib/features/flashcards/data/models/flashcard_model.dart:55-68` — `toJson()` *does* include `srDataJson`, which masks the gap: the model-level JSON round-trip test passes, but the actual Hive persistence path (the TypeAdapter) drops the field.
- Contrast: `StudyGuideAdapter`/`ConceptMapAdapter` in the same file correctly write/read every field of their models; only `Flashcard` has an unannotated field.

## Suggested approach

Add `@HiveField(11)` to `Flashcard.srDataJson` (next free index after `mastery`'s 10), and extend `FlashcardAdapter.read()`/`write()` with field index 11 (`fields[11] as String?` / `writer.writeByte(11); writer.write(obj.srDataJson);`, bumping the field-count byte from 11 to 12). Add an adapter round-trip test in `test/features/flashcards/data/adapters/flashcard_adapters_test.dart` that saves a `Flashcard` with non-null `srDataJson` through the adapter and asserts it survives the read.
