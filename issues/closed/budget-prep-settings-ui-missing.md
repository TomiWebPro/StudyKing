# No Preparation budget settings — student cannot steer where prep tokens go

Status: claimed by sk-builder at 2026-10-15T20:41:59Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Settings → 'Preparation budget': Per-category toggles + token caps (e.g. PDF→KB: 40%,
> Q-bank: 30%, lesson prep: 20%, embeddings: 10%; defaults sensible, all editable). '
> Prepare while I'm away' master switch + quiet-hours; per-syllabus opt-in. Live counters:
> tokens + est. cost per category."

`docs/vision_next_term.md` §4.1:
> "Token principle: preparation of courses must take the majority of tokens."
> "Students must be able to see and steer where tokens go."

## Closeness: MISSING

The settings directory (`lib/features/settings/`) contains AI provider config,
accessibility, profile, backup, and quiet-hours l10n strings — but **no preparation
budget category, no per-category token toggles, no token caps, no "prepare while I'm
away" master switch**. The `LlmTaskManagerScreen` (`llm_task_manager_screen.dart:14-433`)
shows task lists and aggregate token/cost totals but **no budget controls, no category
filters, no budget bars**. The token economy principle (prep dominates) cannot be
steered by the student.

## Severity

Major — students cannot see or control where their LLM tokens go, violating the core
"preparation dominates" thesis.

## Affected area

`lib/features/settings/presentation/settings_screen.dart` — no prep-budget section.
`lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:14-433` — no budget
controls, no category filters, no budget bars.
`lib/core/services/llm_usage_meter.dart` — has `getTotalCostPerTaskType()` but no
per-category budget enforcement.

## Student impact

A student wants to prioritise question-bank expansion over PDF parsing. They open Settings
→ AI Provider but find no "Preparation budget" section. They cannot halve PDF-parsing
spend or cap lesson-prep tokens. They have no visibility into which category consumes
their API quota.

## Steps to reproduce

1. Student opens Settings.
2. Navigate to AI Provider / LLM Task Manager.
3. Observe: no "Preparation budget" controls, no per-category token allocation, no
   "prepare while I'm away" toggle, no budget bars.

## Expected per vision vs Actual

- **Expected:** Settings → "Preparation budget" with per-category toggles + token caps
  (PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%, embeddings: 10%), a master "prepare while
  I'm away" switch, quiet-hours, per-syllabus opt-in, and live token/cost counters.
  `LlmTaskManagerScreen` extended with category filters and budget bars.
- **Actual:** Settings has provider model config and quiet-hours l10n strings
  (`app_en.arb:3437-3447`) but no budget UI. `LlmTaskManagerScreen` shows aggregate totals
  only (lines 145–231) — no category breakdown, no caps, no toggles.

## Code analysis

- `lib/features/settings/presentation/settings_screen.dart` — no prep-budget section.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:145-231` —
  `_buildTokenUsageMeter()` shows total tokens/cost, done/failed counts; no per-category
  breakdown or budget controls.
- `lib/core/services/llm_usage_meter.dart` — `getTotalCostPerTaskType()` exists but is not
  surfaced in any UI.
- `lib/l10n/app_en.arb:3437-3447` — "Quiet Hours" strings exist but no budget strings.

## Solidification criteria

A student can open Settings → "Preparation budget" and see sliders for PDF→KB, Q-bank,
lesson prep, and embeddings (default 40/30/20/10%), toggle "prepare while I'm away," set
quiet hours, and view live token/cost counters per category. The `LlmTaskManagerScreen`
shows budget bars next to each task.
