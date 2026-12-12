# Exam difficulty distribution buckets misaligned with the app's 1–3 difficulty scale — hard questions can never be selected

**Severity:** major
**Affected area:** Practice — `lib/features/practice/services/exam_session_service.dart` (`selectQuestions`); also reached from the exam setup UI (`lib/features/practice/presentation/screens/exam_session_screen.dart`) and the mentor agent tool (`lib/features/mentor/services/tools/create_practice_session_tool.dart`)
**Reported by:** codebase audit

## Description

`ExamSessionService.selectQuestions` buckets questions with a 1–5 scale (`easy ≤ 2`, `medium == 3`, `hard ≥ 4`), but the application's actual difficulty scale is 1–3:

- `lib/core/utils/label_helpers.dart:29-44` — `difficultyWord` documents "Maps a 1–3 difficulty int" and maps 1→Easy, 2→Medium, 3→Hard (anything else renders the raw number).
- `lib/features/questions/presentation/question_bank_screen.dart:747-756` — the question-creation UI only ever produces `difficultyValue` 1, 2, or 3.
- Seed data (`lib/features/subjects/data/curriculum_seed_data.dart`) uses difficulty 1 and 3.
- `Question.difficulty` defaults to 1 (`lib/core/data/models/question_model.dart:80`).

Consequences on real data (difficulty 1–3):

- **Hard bucket is unsatisfiable** — `hardMinDifficulty = 4` matches nothing, so any `hardCount > 0` selects zero hard questions; the shortfall is silently backfilled from the shuffled leftovers (`selectQuestions` fallback branch), i.e. the "hard" slider is a no-op that yields random questions.
- **Medium bucket returns hard questions** — `mediumDifficulty = 3` selects difficulty-3 questions, which the app itself labels "hard" via `difficultyWord`.
- **Easy bucket leaks medium questions** — `easyMaxDifficulty = 2` sweeps difficulty-1 *and* difficulty-2 questions into "easy".

`readiness_scorer.dart:224` shows the same scale confusion: `(question.difficulty - 1) / 4.0` assumes a 1–5 scale, so on the real 1–3 scale difficulty contributes at most 0.025 of its intended 0.05 weight.

The existing test `test/features/practice/providers/practice_providers_test.dart:450` ("handles difficulty distribution") only asserts `selected.length == 3` and never checks which difficulties landed in which bucket, so it passes despite the mis-bucketing.

## Steps to reproduce

1. Create a subject with questions of difficulty 1, 2, and 3 (Question bank → add question; difficulty slider offers Easy/Medium/Hard only).
2. Practice → Exam setup → set difficulty distribution: 1 easy / 1 medium / 1 hard, question count 3.
3. Start the exam.

**Expected vs Actual**

- **Expected:** the exam contains one difficulty-1, one difficulty-2, and one difficulty-3 question.
- **Actual:** the "hard" slot is filled by a random leftover question (hard bucket empty), the "medium" slot is filled by a difficulty-3 (hard) question, and the "easy" slot may be a difficulty-2 (medium) question. The requested distribution is never honored.

## Code analysis

- `lib/features/practice/services/exam_session_service.dart:173-210` — `selectQuestions`:
  ```dart
  const easyMaxDifficulty = 2;    // line 189 — swallows difficulty 1 AND 2
  const mediumDifficulty = 3;     // line 190 — matches the app's HARD questions
  const hardMinDifficulty = 4;    // line 191 — unreachable on the 1–3 scale
  final easy = candidates.where((q) => q.difficulty <= easyMaxDifficulty).toList()..shuffle();
  final medium = candidates.where((q) => q.difficulty == mediumDifficulty).toList()..shuffle();
  final hard = candidates.where((q) => q.difficulty >= hardMinDifficulty).toList()..shuffle();
  ```
- `lib/core/utils/label_helpers.dart:31` — `difficultyWord(int value, AppLocalizations l10n)`: `case 1: easy; case 2: medium; case 3: hard; default: raw number` — the canonical 1–3 mapping.
- `lib/features/questions/presentation/question_bank_screen.dart:747-756` — `difficultyValue` only ever 1/2/3.
- `lib/features/mentor/services/tools/create_practice_session_tool.dart:365-375` — the mentor agent forwards LLM-provided `easyCount/mediumCount/hardCount` into the same broken selection.

## Suggested approach

1. Align the buckets with the canonical 1–3 scale: easy `difficulty == 1` (or `<= 1`), medium `difficulty == 2`, hard `difficulty >= 3`; or normalize the scale once (e.g. a shared `DifficultyBands` helper used by both `selectQuestions` and `readiness_scorer`).
2. Fix `readiness_scorer.dart:224` normalization to the same scale (`(difficulty - 1) / 2.0` for 1–3, or keep `/4.0` only if the scale is deliberately widened to 1–5 everywhere including the creation UI).
3. Strengthen the test at `test/features/practice/providers/practice_providers_test.dart:450` to assert the selected questions' difficulties match the requested distribution (behavioral assertion, per AGENTS.md).
