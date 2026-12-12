# Per-subject preparation opt-in toggle is never enforced at runtime — disabled subjects still consume prep tokens

Status: claimed by sk-vision-solidifier at 2026-10-16T19:24:31Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Settings → 'Preparation budget': Per-category toggles + token caps (e.g.
> PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%, embeddings: 10%; defaults
> sensible, all editable)."

> "'Prepare while I'm away' master switch + quiet-hours; **per-syllabus
> opt-in.**"

> "All prep jobs are visible tasks (`queued → running → done/failed`,
> retry/cancel) — the existing task-manager portal is the UI, extended with
> category filters and budget bars. Reuse `IdleTask`/`LlmTask` types; do not
> invent a parallel tracker."

## Closeness: MISSING

The per-subject preparation opt-in UI exists in Settings (`_PerSubjectPrepSection`,
`settings_screen.dart:2336-2385`) and toggles subjects in `PrepBudget.disabledSubjects`.
The `PrepBudget.isPrepEnabledForSubject` method is defined (`prep_budget.dart:147-150`)
and exposed through `PrepBudgetService.isPrepEnabledForSubject`
(`prep_budget.dart:285-286`). The Settings widget even documents its intent at
`settings_screen.dart:2338`:

> "toggling off adds the subject to `PrepBudget.disabledSubjects` so the
> IdleExecutor skips prep for it."

That promise is **never fulfilled**. The `isPrepEnabledForSubject` method is called
in exactly one place at runtime — `settings_screen.dart:2385` — solely to render the
toggle's checked/unchecked state. Neither `IdleExecutor._tryExecuteNext()` nor any
prep tool (`IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`,
`RefreshMasteryTool`) ever consults `disabledSubjects` before spending tokens. A
student who disables Chemistry prep will still see Chemistry textbooks parsed and
embedded by the off-period queue, consuming tokens from the PDF→KB budget category
they thought they had turned off.

The quiet-hours guard IS wired into `IdleExecutor` (`idle_executor.dart:137-146`,
via the injected `_shouldDeferForQuietHours` callback), and `PrepBudgetService`
exposes `shouldDeferForQuietHours` (`prep_budget.dart:282`). But the per-subject
opt-in counterpart — `isPrepEnabledForSubject` — has no runtime enforcement path
at all. It is display-only.

We are not getting closer on this specific gap: the toggle exists but the
enforcement gate is simply absent.

## Severity

Medium — a student cannot actually opt out of prep for a specific subject. The
Settings UI implies control ("so the IdleExecutor skips prep for it") but the
execution layer ignores it entirely. For a student with limited API budget or a
subject they are not currently studying, this silently burns tokens they believed
were disabled.

## Affected area

- `lib/core/services/prep_budget.dart:79` — `PrepBudget.disabledSubjects` field
  (the persisted set the toggle writes to).
- `lib/core/services/prep_budget.dart:147-150` — `PrepBudget.isPrepEnabledForSubject()`:
  returns `false` when `disabledSubjects` contains the subject; `true` otherwise.
- `lib/core/services/prep_budget.dart:285-286` — `PrepBudgetService.isPrepEnabledForSubject()`
  delegates to `budget.isPrepEnabledForSubject(subjectId)`.
- `lib/core/services/llm_agent/idle_executor.dart:126-178` — `_tryExecuteNext()`
  checks `_shouldDeferForQuietHours` (quiet-hours) but never calls
  `isPrepEnabledForSubject`. An `IdleTask` has `feature` and `taskType` fields
  (`idle_executor.dart:15-16`) but no `subjectId`, so even if the check existed it
  would not know which subject to ask about.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart` — has access to
  the subject via source metadata but calls `_taskManager?.completeTask(taskId)`
  (`ingest_pdf_to_kb_tool.dart:119`) without consulting `isPrepEnabledForSubject`.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:70-149` —
  generates lesson prep without checking `isPrepEnabledForSubject`.
- `lib/core/providers/prep_budget_providers.dart` —
  `PrepBudgetService` is provided but `isPrepEnabledForSubject` is never injected
  into the `IdleExecutor` or prep-tool provider graph.
- `lib/features/settings/presentation/settings_screen.dart:2385` — the **only**
  runtime call site; reads the toggle state for display only.

## Student impact

A student is taking a break from Chemistry but continues with Biology. They open
Settings → Preparation budget → Per-subject prep and toggle Chemistry off,
expecting no Chemistry textbooks will be processed or pre-generated while they
are away. They leave the app overnight. When they return, the LLM Task Manager
shows two `pdf_ingestion` background tasks — both consumed tokens from the PDF→KB
budget. One is for a Chemistry textbook they explicitly opted out of. The
`isPrepEnabledForSubject` method existed but was never called, so the toggle was
a no-op. The student's PDF→KB budget is now partially spent on a subject they
wanted paused.

## Steps to reproduce (real student journey)

1. Student adds two subjects: "Biology" (id: `bio`) and "Chemistry" (id: `chem`).
2. Student opens Settings → Preparation budget → Per-subject prep.
3. Student toggles Chemistry **off** (adds `chem` to `disabledSubjects`).
4. Student uploads a Chemistry textbook PDF and a Biology textbook PDF.
5. The idle/off-period queue triggers `IngestPdfToKbTool` for both PDFs.
6. Observe: both ingestion tasks run regardless of the `disabledSubjects` toggle.
   `PrepBudgetService.isPrepEnabledForSubject('chem')` returns `false` but is
   never called by `IdleExecutor` or the tool.

## Expected per vision vs Actual

- **Expected:** `IdleExecutor._tryExecuteNext()` checks
  `isPrepEnabledForSubject(task.subjectId)` before running a prep task for that
  subject; disabled subjects are skipped (or deferred) and never consume tokens.
  Each prep tool checks the gate before invoking the LLM.
- **Actual:** The toggle writes to `disabledSubjects` and the Settings UI reads
  it for display, but no enforcement path exists. Both PDFs are ingested;
  Chemistry prep consumes tokens the student believed were disabled.

## Code analysis

- `lib/core/services/prep_budget.dart:73-100` — `PrepBudget` data class with
  `disabledSubjects` field, `copyWith`, `defaults`, and
  `isPrepEnabledForSubject()` (line 147).
- `lib/core/services/prep_budget.dart:280-286` — `PrepBudgetService` wrapper
  exposes `isPrepEnabledForSubject()` but `IdleExecutor` has no reference to
  `PrepBudgetService`.
- `lib/core/services/llm_agent/idle_executor.dart:9-32` — `IdleTask` model has
  `feature` and `taskType` fields but **no `subjectId`** field, so the executor
  cannot even identify which subject a task belongs to.
- `lib/core/services/llm_agent/idle_executor.dart:126-178` — `_tryExecuteNext()`:
  ```dart
  // Quiet-hours check exists:
  if (_shouldDeferForQuietHours != null &&
      _shouldDeferForQuietHours(DateTime.now())) { ... }
  // But no isPrepEnabledForSubject(subjectId) check anywhere.
  ...
  if (taskId.isNotEmpty) _llmTaskManager?.completeTask(taskId);
  ```
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:53` — has
  access to source metadata including subject; line 119 calls
  `_taskManager?.completeTask(taskId)` without a `canSpend`/`isPrepEnabled`
  check.
- `lib/core/providers/prep_budget_providers.dart` — `PrepBudgetService`
  provider exists but is not injected into the `IdleExecutor` or `llmAgentToolsProvider`
  graph.
- `lib/features/settings/presentation/settings_screen.dart:2385` — the **sole**
  runtime call:
  ```dart
  final isEnabled = budget.isPrepEnabledForSubject(subject.id);
  ```
  (display only; no execution-path use.)

## Solidification criteria

A student toggles Chemistry off in Settings → Per-subject prep, uploads a
Chemistry textbook and a Biology textbook, and waits for the idle queue to run.
In the LLM Task Manager, only the Biology ingestion appears; the Chemistry
task is either skipped (not created) or deferred with a log entry stating
"subject disabled by student." A unit test on `IdleExecutor` constructs an
`IdleTask` with a `subjectId`, sets `disabledSubjects: {'chemistry'}`, calls
`processNext()`, and asserts the task is not executed. A service test on
`PreGenerateLessonTool` with a disabled subject asserts the LLM is not called
and no tokens are consumed.
