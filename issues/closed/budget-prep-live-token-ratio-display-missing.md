# LlmTaskManagerScreen does not display prep-vs-live token ratio — students cannot verify the token economy thesis
Status: claimed by vision-solidifier at 2026-10-16T15:33:21Z
## Vision ref

`docs/vision_next_term.md` §0 (Thesis):
> "Token principle: preparation of courses must take the majority of tokens, not
> live chat. Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category (extend `LlmTaskManager` /
> `LlmUsageMeter` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #1):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens >
> live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

## Closeness: DRIFTING

The prep-budget enforcement primitive exists (`PrepBudgetService` in
`prep_budget.dart`) with `totalPrepTokens()` (line 230) that reads live from
`LlmUsageMeter.getTotalTokensPerTaskType()`. The `LlmTaskManagerScreen` displays
per-category prep budget bars and a total token/cost usage meter. But **no screen
element displays the prep-vs-live token ratio** — the split that the entire §0
thesis ("preparation dominates tokens") and §4.4 acceptance criterion hinge on.

`PrepBudgetService.totalPrepTokens()` is defined but never called from
`llm_task_manager_screen.dart`. There is no `totalLiveTokens()` companion
method, and the screen's token usage meter (`_buildTokenUsageMeter`, lines
168-254) only shows an undifferentiated total across all task types. A student
who configured "Prepare while I'm away" with quiet hours and per-category caps
can see per-category prep spend (via `_buildPrepBudgetBars`) but **cannot see
what fraction of their total tokens went to prep vs. live chat** — the core
transparency the vision demands.

The existing open issue `budget-prep-live-token-ratio-test-missing.md` covers
the missing *test* that programmatically proves prep > live. This issue covers
the **missing UI display** of that ratio — a distinct gap. The student-facing
transparency ("students must be able to see where tokens go") is incomplete
even if the backend aggregates are correct.

We are getting closer (budget service + per-category bars + token meter exist;
registration of prep tools is now wired), but the headline transparency metric
— "X% of tokens went to preparation, Y% to live lessons" — is absent from the
portal the vision explicitly names.

## Severity

Medium — students cannot verify or be confident that the token economy is
working as the vision thesis promises (prep dominates live).

## Affected area

- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:145` —
  `if (hasTokenData) _buildTokenUsageMeter(context, tasks, l10n)` renders only
  an aggregate meter; no prep-vs-live split is shown.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:168-254` —
  `_buildTokenUsageMeter` computes `totalTokens` as `tasks.fold<int>((sum, t) =>
  sum + t.tokensUsed)` — all task types mixed, no categorization into prep vs
  live.
- `lib/core/services/prep_budget.dart:230-237` — `totalPrepTokens()` exists and
  is correct, but is never called from the task-manager screen.
- `lib/core/services/prep_budget.dart` — no `totalLiveTokens()` method exists;
  the complement of `totalPrepTokens()` is not expressible through the service.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:101-143` —
  builds only prep budget bars (`_buildPrepBudgetBars`) and token usage meter;
  no third section for the prep-vs-live ratio or a "prep dominance" indicator.
- `lib/core/services/llm_task_manager.dart` — no aggregate query for live-only
  token spend (tutor + mentor + evaluation + generation + summarization +
  transcription task types).

## Student impact

A student who enabled "Prepare while I'm away" and set category caps wants to
confirm that most of their token budget is going to off-period preparation, not
live chat. Opening the LlmTaskManagerScreen, they see per-category prep bars
(0/200 000 tokens for PDF ingestion, etc.) and a total of 5 200 tokens used,
but **cannot see whether those tokens were spent on prep or live lessons**. If
the off-period queue is broken and 90% of tokens went to live chat, the student
has no visibility into this — directly undermining vision §0 ("Students must be
able to see where tokens go") and §4.4 ("prep tokens > live tokens").

## Steps to reproduce

1. Student configures Settings → Preparation budget with default category caps
   and quiet-hours.
2. Student uploads a PDF (triggers off-period prep) and has several live mentor
   chats.
3. Open the LlmTaskManagerScreen. Observe the "Token usage summary" section
   (lines 168-254): it shows total tokens, total cost, completed count, and
   failed count — but **no prep-vs-live breakdown**.
4. The `PrepBudgetService.totalPrepTokens()` method exists
   (`prep_budget.dart:230`) and correctly sums `getTotalTokensPerTaskType()` for
   all `PrepCategory` keys, but it is never invoked by the screen.

## Expected per vision vs Actual

- **Expected:** The `LlmTaskManagerScreen` shows a "Token allocation" section
  (or extends the token usage meter) displaying the prep-vs-live ratio:
  e.g. "72% preparation (3 744 tokens) / 28% live (1 456 tokens)".
  `PrepBudgetService` exposes `totalPrepTokens()` (exists) and `totalLiveTokens()`
  (missing), and the screen calls both to render a ratio bar.
- **Actual:** `prep_budget.dart:230` has `totalPrepTokens()` but no
  `totalLiveTokens()`. `llm_task_manager_screen.dart:145` calls
  `_buildTokenUsageMeter` which folds all `task.tokensUsed` into a single total
  with no prep/live categorization.

## Code analysis

- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:143`:
  `_buildPrepBudgetBars(context, l10n, budgetService)` — prep-only, per category.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:168-180`:
  `_buildTokenUsageMeter` — `totalTokens` = `tasks.fold<int>(0, (sum, t) =>
  sum + (t.tokensUsed > 0 ? t.tokensUsed : 0))` — all types, no split.
- `lib/core/services/prep_budget.dart:230-237`:
  `int totalPrepTokens()` — sums `getTotalTokensPerTaskType()` for all
  `PrepCategory.taskTypeKey` values. **Never referenced** by the screen.
- `lib/core/services/prep_budget.dart` — no `totalLiveTokens()` method.
- `lib/core/services/llm_usage_meter.dart:190-197`:
  `getTotalTokensPerTaskType()` returns `Map<String, int>` keyed by taskType —
  the screen could compute the ratio but does not.

## Solidification criteria

A student opens `LlmTaskManagerScreen` and sees a "Token allocation" row in the
usage meter section showing: "Prep: 3 744 tokens (72%) | Live: 1 456 tokens
(28%)". `PrepBudgetService` gains a `totalLiveTokens()` method returning
`LlmUsageMeter.getTotalTokens() - totalPrepTokens()`. The screen renders the
ratio as a labeled bar or pair of stat cards. A widget test feeds a fake
`LlmUsageMeter` with known prep and live records and asserts the screen
displays the correct percentage. A service test on
`PrepBudgetService.totalLiveTokens()` returns `total - prep` for a fake meter.
