# `getPracticeQuestions` never returns new/unseen questions (null `nextReview` excluded)

**Severity:** minor
**Affected area:** Practice / spaced repetition — `lib/features/practice/services/spaced_repetition_service.dart` (`getPracticeQuestions`)
**Reported by:** codebase audit

## Description

`getPracticeQuestions` (doc comment: "Get all practice questions for a subject") filters with:

```dart
final practiceQuestions = all.where((q) =>
    (q.nextReview ?? DateTime.now()).isBefore(DateTime.now()) &&
    q.subjectId == subjectId);
```

Newly ingested questions have `nextReview == null` (the `Question` model default — the ingestion pipeline never sets it: `lib/features/ingestion/services/content_pipeline.dart:606-635` creates questions without `nextReview`). For those, the predicate evaluates `DateTime.now().isBefore(DateTime.now())` → `false`, so **every never-practiced question is excluded**. `nextReview` is only assigned after a question has already been practiced once (`SpacedRepetitionService.updateNextReviewDate` via `MasteryRecorder.recordAttempt`, `lib/features/practice/services/mastery_recorder.dart:221`) or via CSV import — a chicken-and-egg that makes new content unreachable through the spaced-repetition entry points.

Callers show misleading empty states as a result:
- `practice_screen.dart:450-456` → "All caught up" sheet for a subject whose questions are all new.
- `practice_session_screen.dart:211-216` (`_loadSrDueQuestions`) → "no questions" dialog.
- `focus_timer_screen.dart:192,479` → due counts of 0.
- `mentor/services/tools/create_practice_session_tool.dart:163` → empty practice session.

(The ordinary non-SR practice path uses `questionRepo.getBySubject` and still includes new questions, so regular practice is unaffected.)

## Steps to reproduce

1. Ingest new content for a subject (all questions get `nextReview == null`).
2. Tap the spaced-repetition practice entry point for that subject.
3. Observe the result.

**Expected vs Actual**

- **Expected:** per its contract ("all practice questions"), never-practiced questions (null `nextReview`) are included so new content can be practiced; an empty result means genuinely no questions.
- **Actual:** new questions are silently excluded; the app reports "All caught up" / "no questions" despite having unseen content.

## Code analysis

- `lib/features/practice/services/spaced_repetition_service.dart:195-198` — `(q.nextReview ?? DateTime.now()).isBefore(DateTime.now())` excludes null-`nextReview` questions.
- `lib/core/data/models/question_model.dart:64,95` — `nextReview` is nullable with no default.
- `lib/features/ingestion/services/content_pipeline.dart:606-635` — LLM-generated questions are created without `nextReview`.
- `lib/features/practice/services/mastery_recorder.dart:221` — `nextReview` is only set after a first practice.
- `lib/features/practice/presentation/screens/practice_screen.dart:450-456` — "All caught up" empty state.

## Suggested approach

Include questions with `nextReview == null` (never scheduled) in `getPracticeQuestions`, e.g. `(q.nextReview == null || q.nextReview!.isBefore(DateTime.now()))`. If the intent is strictly "due review only", rename the method and route new questions through the regular practice path, updating the misleading "All caught up" empty state to distinguish "no due reviews" from "no questions". Add a unit test with a null-`nextReview` question asserting it is returned.
