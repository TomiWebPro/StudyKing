# Question Hive adapter silently drops `srDataJson` — SM-2 state is never persisted

Status: claimed by opencode-agent at 2026-10-14T04:54:47Z
**Severity:** high
**Affected area:** Questions — `lib/features/questions/data/adapters/question_adapter.dart`, `lib/features/practice/services/mastery_recorder.dart`, `lib/features/practice/services/spaced_repetition_service.dart`
**Reported by:** inline finder pass (sk-finder rules)

## Description

`Question.srDataJson` (the serialized SM-2 state: repetitions,
easeFactor, previousInterval, lastReview) is deliberately not a
`@HiveField` and is neither written nor read by `QuestionAdapter`.
`write()` declares `writeByte(20)` and writes indices 0–19; `read()`
constructs the `Question` from `fields[0]`..`fields[19]`. Every
`Question` saved to the `questions` Hive box loses its
spaced-repetition state on write.

## Steps to reproduce

1. Answer a practice question so `MasteryRecorder.recordAttempt()`
   runs (`mastery_recorder.dart:227-234` does
   `question.copyWith(nextReview: …, srDataJson: _serializeSrData(...))`
   then `_questionRepo.save(...)`), or `SpacedRepetitionService`
   (`spaced_repetition_service.dart:113-117`) updates the next review.
2. Re-read the question from the `questions` box (new repository
   call, or after an app restart).
3. Check `question.srDataJson`.

**Expected vs Actual**

- **Expected:** `srDataJson` round-trips through Hive like
  `nextReview` (field 18); repetitions/easeFactor accumulate across
  reviews and app restarts.
- **Actual:** `srDataJson` is always `null` after the question is
  re-read from the box; `_deserializeSrData` falls back to the
  default `QuestionSRData` (repetitions = 0, easeFactor = 2.5), so
  every review after a restart is treated as a first review and
  intervals never grow.

## Code analysis

- `lib/features/questions/data/adapters/question_adapter.dart:42` —
  `writeByte(20)` field count.
- `question_adapter.dart:15-36` — `read()` covers `fields[0]`..`fields[19]`.
- `question_adapter.dart:40-83` — `write()` writes indices 0..19 only.
- `lib/core/data/models/question_model.dart` — `srDataJson` is not a
  HiveField (by design; the JSON path persists it, which is why
  export/import tests pass and the gap is masked).
- Write paths relying on it: `mastery_recorder.dart:229`,
  `spaced_repetition_service.dart:115`.
- Identical defect class to the closed
  `flashcard-adapter-drops-srdatjson-field` issue, but in the
  questions feature / `questions` box — a different adapter, so a
  distinct bug.

## Suggested approach

Mirror the closed flashcard fix: write `obj.srDataJson` at field
index 20 in `write()` (bump the field-count byte to 21) and read
`fields[20] as String?` in `read()`. Add an adapter round-trip test
in `test/features/questions/data/adapters/question_adapter_test.dart`
that saves a `Question` with non-null `srDataJson` through the
adapter and asserts it survives the read.
