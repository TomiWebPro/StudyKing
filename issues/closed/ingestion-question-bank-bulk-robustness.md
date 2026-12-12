# Question bank not robust for 500-question imports — ID-only dedup unwired, variant family unshown, no bulk review
Status: claimed by sk-vision-solidifier at 2026-10-18T03:46:41Z
## Vision ref

`agent_must_read.md` §13 (question system central: organized, categorized, linked, variants, measures understanding) — a 500-question textbook import must land organized, deduplicated, variant-linked, and triageable.

## Closeness: FRAGILE

Single create/edit/import/export works with round-trippable schema; bulk scale does not. Import dedup exists but is never fed IDs; variant family is stored but shown as a number; explanation/markscheme required at generation but optional everywhere else; 500 rows import straight to repo with no preview/progress/triage.

## Severity

Major — bank correctness + triage at import scale.

## Affected area

- `lib/core/utils/question_import_utils.dart`
- `lib/features/questions/presentation/question_bank_screen.dart`
- `lib/features/questions/data/repositories/question_repository.dart`

## Description

- Dedup is ID-equality only (`importFromJson/Csv/JsonString` accept `existingIds={}` + `ConflictStrategy.skipExisting`, `question_import_utils.dart:32-68,358-374`) and call sites never supply IDs (`question_bank_screen.dart:370,413`) → `skippedDueToConflict` always 0; snackbar duplicate count (`:433-439`) can only show malformed. No normalized-text/fuzzy dedup; text import has none at all; generation-time `seenTexts` (`content_pipeline.dart:658-668`) not reused.
- Text import admits markscheme-less rows (`:285-293` bare `typedAnswer`; `:306-356` `explanation:null`, markscheme only if answer non-empty).
- Variant family stored (`question_model.dart:28` `variantIds`/`variantGroupId`; repo `getVariantFamily:148-178`/`linkVariant:180-211`; service `question_variant_service.dart`) but bank UI shows only a count chip (`question_bank_screen.dart:1398-1399`); no family expansion/grouping in list (`:1344-1436`).
- Enforcement split: pipeline requires explanation (`content_pipeline.dart:1020-1021`) + options/answer checks (`:997-1010`); bank create/edit permit null (`question_bank_screen.dart:793-824,902-933`); CSV V18/V13 nullable (`question_import_utils.dart:140-143,183,195-198,227`).
- No bulk review: `_batchImportQuestions:335-390` and `_importFromCsvFile:411-473` run sequential `create` loops with one `setState` + count snackbar; no preview, per-row validation, progress bar, cancel, paginated triage, or bulk accept/reject/edit.

## Student impact

500 textbook questions import with duplicates kept, variant siblings ungrouped, some rows explanation-less, and no chance to review before they pollute practice/scoring. The "organized, categorized" bank becomes a pile.

## Steps to reproduce

1. Import 500 textbook questions (text/CSV) with overlaps + variant siblings.
2. Observe straight-to-repo import, zero conflict skips, variant count chips but no family view, explanation-less rows saved.
3. Practice surfaces duplicates as independent questions.

## Expected per vision vs Actual

- **Expected:** text/fuzzy dedup wired, variant families grouped/expandable, explanation/markscheme policy enforced (or explicit draft state), paginated bulk-review with accept/reject/edit + progress/cancel.
- **Actual:** ID-only unwired dedup, count-chip variants, split enforcement, no review UI.

## Code analysis (file:line)

- `lib/core/utils/question_import_utils.dart:32-68,140-143,183-198,227,285-356,358-374`.
- `lib/features/questions/presentation/question_bank_screen.dart:335-473,793-824,902-933,1344-1436,1398-1399`.
- `lib/core/data/models/question_model.dart:28,70-166`; `lib/features/questions/data/repositories/question_repository.dart:148-211`.
- `lib/core/utils/question_export_utils.dart:14-84` (export side is schema-complete).

## Solidification criteria

500-row import shows dedup hits (text-level), variant families grouped, validation-flagged rows triaged in a paginated review with bulk actions + progress/cancel; test imports overlapping/variant/explanation-less rows and asserts dedup + grouping + draft-flagging.
