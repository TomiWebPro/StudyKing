# EnqueueQuestionVariantsTool skips per-subject opt-in gate before spending prep tokens

Status: claimed by tomi-fixer:4136798 at 2026-10-18T10:44:02Z
## Vision ref

`docs/vision_next_term.md` §4.2:
> "Prepare while I'm away" master switch + quiet-hours; per-syllabus opt-in.

> Student-adjustable expenditure — per-category toggles + token caps, master switch + quiet-hours, per-syllabus opt-in.

> Guardrails: prep never mutates schedules/commitments without explicit confirmation; every auto-created artefact is marked `ai-generated + validation status`.

`lib/core/services/prep_budget.dart` `PrepBudget.isPrepEnabledForSubject` (lines 154–161): returns false when the subject has been explicitly disabled by the student via the per-subject prep toggle in Settings.

## Closeness: DRIFTING

The per-subject opt-in gate is enforced consistently in two of the three heavy prep tools (`IngestPdfToKbTool` at `ingest_pdf_to_kb_tool.dart:96-111` and `PreGenerateLessonTool` at `pre_generate_lesson_tool.dart:84-101`, both calling `budgetService.isPrepEnabledForSubject(subjectId)` and returning a `deferrable` failure before any LLM call). `RefreshMasteryTool` is a light task with no subject context and only logs budget pressure, so it does not need the gate.

`EnqueueQuestionVariantsTool` is a heavy prep tool (`PrepCpuClass.heavy`, `estimatedTotalTokens = 8000`) that fetches the source `Question` and has `question.subjectId` available — yet it never consults `isPrepEnabledForSubject` before calling the variant-generation service. A student who toggled Chemistry off in Settings will still see Chemistry prep tokens burn on variant generation, contradicting the per-syllabus opt-in contract.

## Severity

MAJOR — silently burns the student's prep budget on a syllabus they explicitly paused; undermines the §4.4 token-economy thesis (prep tokens > live tokens) by wasting the limited PDF→KB cap on skipped subjects.

## Affected area

- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart`
- `test/features/mentor/services/tools/enqueue_question_variants_tool_test.dart`
- `lib/core/services/prep_budget.dart` (no change — the gate already exists)

## Description

`EnqueueQuestionVariantsTool.execute()` validates `questionId`, checks the budget cap, then fetches the source question:

```dart
final fetchResult = await _questionRepo.get(questionId);
final question = fetchResult.data;
```

The `Question` model has a required `subjectId` field (`question_model.dart:22`). After fetching, the tool proceeds directly to `_generateVariants(question, count)` and records spend — without checking `budgetService.isPrepEnabledForSubject(question.subjectId)`.

Compare with `IngestPdfToKbTool.execute()` which does:

```dart
final subjectGate = _budgetService;
if (subjectGate != null &&
    subjectId.isNotEmpty &&
    !subjectGate.isPrepEnabledForSubject(subjectId)) {
  return {'success': false, 'error': ..., 'deferrable': true};
}
```

`EnqueueQuestionVariantsTool` has the identical `_budgetService` dependency but omits this check.

## Student impact

A student uses Settings → "Per-subject preparation" to pause Chemistry prep (e.g. exam is over, they won't need more practice questions). The background queue continues generating Chemistry question variants overnight, silently consuming tokens from the question_variants budget cap that should be reserved for active syllabi. The student cannot see why their Q-bank prep budget is lower than expected.

## Steps to reproduce

1. Student toggles Chemistry prep off in Settings → `disabledSubjects` contains `'chemistry'`.
2. An off-period `IdleExecutor` enqueues an `EnqueueQuestionVariantsTool` task for a Chemistry question (subjectId == 'chemistry').
3. `IdleExecutor`'s subject gate defers the task at `idle_executor.dart:220-228` IF the enqueue path supplies `subjectId`. However, the **mentor agent can invoke this tool directly** (bypassing IdleExecutor), and `EnqueueQuestionVariantsTool.execute()` itself does not re-enforce the gate.
4. The variant service is called, LLM tokens are consumed, and `usageMeter` records spend under `question_variants` — all for a disabled syllabus.

## Expected per vision vs Actual

- **Expected:** `EnqueueQuestionVariantsTool` checks `budgetService.isPrepEnabledForSubject(question.subjectId)` after fetching the question and before calling `_generateVariants`. When disabled, returns `{ 'success': false, 'error': 'Subject <id> prep disabled by student', 'deferrable': true }` — no LLM call, no token spend, no task creation.
- **Actual:** The subject gate is never checked. Variant generation proceeds regardless of the student's per-subject toggle.

## Code analysis (file:line)

- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart:87-99` — budget cap check present; per-subject opt-in check **absent**.
- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart:109-116` — question fetched with `subjectId` available but no gate consulted.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:96-111` — reference implementation of the gate (subjectId checked before budget).
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:84-101` — reference implementation of the gate.
- `lib/core/services/prep_budget.dart:158-161` — `isPrepEnabledForSubject(String subjectId)` predicate.

## Solidification criteria

- `EnqueueQuestionVariantsTool.execute()` skips the variant service and LLM spend when the source question's subject is in `disabledSubjects`, returning a `deferrable` failure with no tokens recorded on `LlmUsageMeter`.
- `EnqueueQuestionVariantsTool.execute()` proceeds normally for subjects not in `disabledSubjects`.
- New test group `per-subject opt-in enforcement` in `enqueue_question_variants_tool_test.dart` covering both the disabled-subject skip and the enabled-subject pass cases (mirroring the existing groups in `ingest_pdf_to_kb_tool_test.dart:214`).
- `flutter analyze` clean for touched files; `flutter test` on touched files passes.
