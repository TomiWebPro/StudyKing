# Quiet-hours and per-syllabus opt-in for prep budget not wired — l10n strings exist but are unused
Status: claimed by sk-prep-builder at 2026-10-16T02:19:03Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Settings → 'Preparation budget': Per-category toggles + token caps (e.g. PDF→KB: 40%,
> Q-bank: 30%, lesson prep: 20%, embeddings: 10%; defaults sensible, all editable).
> 'Prepare while I'm away' master switch + quiet-hours; per-syllabus opt-in."

`agent_must_read.md` §98:
> "The system should proactively engage students with reminders, prompts, revision
> nudges, lesson notifications, accountability messaging, and practice encouragement."

`agent_must_read.md` §100:
> "System should nudge student to keep learning whilest prevent student from overworking
> and stress."

## Closeness: DRIFTING

The `_PrepBudgetSection` widget (`settings_screen.dart:2117`) implements the vision §4.2
per-category sliders (40/30/20/10%), the "Prepare while I'm away" master switch, and live
token/cost counters via `PrepBudgetService`. The `IdleExecutor` already defers heavy prep
under CPU/battery pressure via `SystemMonitorService.canRunHeavyPrepNow()`
(`idle_executor.dart:90`).

However, **two vision-critical controls remain unbuilt**:

1. **Quiet-hours** — The l10n strings `quietHours`, `quietHoursStart`, `quietHoursEnd`
   exist in `app_en.arb` (lines 3437-3447) and `app_es.arb`, and are generated into
   `app_localizations.dart` (line 4425+), but **zero production widget references them**.
   A grep across `lib/` for `quietHours` returns only the generated l10n accessor — no
   `QuietHoursPicker` or `TimeRangeSelector` exists, and `IdleExecutor` /
   `LlmAgent.enqueueBackgroundTask` never consults a quiet-hours window. The
   `SystemMonitorService` also has no concept of a time-based deferral window.

2. **Per-syllabus opt-in** — Vision §4.2 explicitly requires "per-syllabus opt-in" (a
   student should be able to say "prepare Chemistry lessons during quiet hours but not
   Physics"), but no UI or model field exists for per-syllabus prep toggles. The
   `PrepBudget` model (`prep_budget.dart:53-127`) has only a global `enabled` switch and
   per-`PrepCategory` caps — no per-syllabus dimension.

The closed issue `budget-prep-settings-ui-missing.md` lists quiet-hours and per-syllabus
opt-in in its solidification criteria ("toggle 'prepare while I'm away,' set quiet
hours, and view live token/cost counters per category"), but was closed after the
budget sliders were added — the quiet-hours and per-syllabus controls were never
implemented.

We are getting closer (budget sliders + live counters exist), but the two controls that
let a student prevent overworking during quiet hours and target prep per-syllabus are
entirely absent — directly undermining vision §100 ("prevent student from overworking
and stress") and §4.2 ("per-syllabus opt-in").

## Severity

Major — without quiet-hours, prep tasks can start at 2am and wake the student or drain
the battery during sleep. Without per-syllabus opt-in, a student studying two subjects
cannot target prep effort per syllabus, undermining the multi-syllabus tracking promise.

## Affected area

- `lib/features/settings/presentation/settings_screen.dart:2117-2200` —
  `_PrepBudgetSection` has master switch + sliders only; **no quiet-hours picker**,
  **no per-syllabus opt-in section**.
- `lib/l10n/app_en.arb:3437-3447` — `quietHours`, `quietHoursStart`, `quietHoursEnd`
  strings exist but are **never referenced** by any widget in `lib/`.
- `lib/l10n/generated/app_localizations.dart:4425-4437` — generated accessors exist but
  have zero call sites outside the generated file.
- `lib/core/services/llm_agent/idle_executor.dart:82-119` — `_tryExecuteNext()` consults
  `_systemMonitor?.canRunHeavyPrepNow()` but has **no quiet-hours check** (no time-of-day
  comparison).
- `lib/core/services/prep_budget.dart:53-127` — `PrepBudget` model has `enabled` and
  `caps` but **no per-syllabus opt-in field**.
- `lib/core/providers/prep_budget_providers.dart:19-73` —
  `PrepBudgetSettingsController` has `setEnabled` / `setCategoryPercent` but **no
  quiet-hours or per-syllabus methods**.

## Student impact

A student sets quiet hours as 22:00–08:00 and goes to sleep. At 2am, `IdleExecutor._tryExecuteNext()`
runs a heavy embeddings task (e.g. 50K tokens of knowledge-base parsing) — no quiet-hours
check exists to defer it. The phone heats up, the fan spins, and the student is woken.
The quiet-hours l10n strings sat ready to label a picker that was never built.

A student with two subjects — IB Math and IB History — wants prep to work on Math during
the day and History at night. There is no way to express per-syllabus prep priorities;
the only lever is the global master switch and four global category sliders.

## Steps to reproduce (real student journey)

1. Student opens Settings → Preparation budget.
2. Observe the section has: master switch ("Prepare while I'm away"), four category
   sliders (PDF→KB, Q-bank, lesson prep, embeddings), and live counter bars.
3. **Search the same screen (or any settings screen) for "Quiet Hours" or a per-syllabus
   prep toggle.** — Nothing is found; the l10n strings are never used.
4. Student sleeps. At 2am, `IdleExecutor._tryExecuteNext()` runs a heavy prep task
   immediately (only checks `_systemMonitor != null`, no time-of-day gate).

## Expected per vision vs Actual

- **Expected:** Settings → Preparation budget includes a "Quiet hours" time-range picker
  (using the existing `quietHours` / `quietHoursStart` / `quietHoursEnd` l10n strings)
   and a per-syllabus opt-in section. `IdleExecutor` refuses non-urgent heavy prep
   during quiet-hours windows. Per-syllabus prep toggles are persisted in `PrepBudget`.
- **Actual:** `_PrepBudgetSection` (`settings_screen.dart:2117`) renders only master
  switch + sliders. The l10n strings are dead. `IdleExecutor` has no time-of-day
  check (`idle_executor.dart:82-95`). `PrepBudget` has no per-syllabus field
  (`prep_budget.dart:53-127`). `PrepBudgetSettingsController`
  (`prep_budget_providers.dart:24-73`) has no quiet-hours or per-syllabus methods.

## Code analysis

- `lib/features/settings/presentation/settings_screen.dart:2117-2169` —
  `_PrepBudgetSection.build()` renders `SwitchListTile` (line 2157), per-category
  sliders (`PrepCategory.values.map` at line 2165), and `PrepBudgetService` counters.
  **No `TimeRangePicker`, no per-syllabus section, no reference to `l10n.quietHours`.**
- `lib/l10n/app_en.arb:3437-3447` — `"quietHours": "Quiet Hours"`, `"quietHoursStart"`,
  `"quietHoursEnd"` — defined but unused.
- `lib/l10n/generated/app_localizations.dart:4425-4437` — `quietHours` / `quietHoursStart`
  / `quietHoursEnd` getters; zero callers outside the generated file.
- `lib/core/services/llm_agent/idle_executor.dart:82-95` —
  `_tryExecuteNext()` checks `_isExecuting` (line 83) and `_systemMonitor?.canRunHeavyPrepNow`
  (line 90) but **no `DateTime.now()` hour comparison**.
- `lib/core/services/prep_budget.dart:53-127` — `PrepBudget` has `enabled` + `Map<PrepCategory, int> caps`; **no syllabus dimension**.
- `lib/core/providers/prep_budget_providers.dart:48-72` —
  `setEnabled()` and `setCategoryPercent()` only; **no `setQuietHours()` or per-syllabus API**.

## Solidification criteria

A student opens Settings → Preparation budget and sees: master switch, four category
sliders, a "Quiet hours" time-range picker (22:00–08:00), and a "Per-subject prep"
section listing each active subject with an on/off toggle. At 2am, `IdleExecutor`
checks the quiet-hours window and defers the heavy embeddings task until 08:00. A unit
test on `IdleExecutor._tryExecuteNext()` with a fake clock at 2am and a `PrepBudget`
with `quietHoursStart: 22, quietHoursEnd: 8` asserts the heavy task is left in the queue
when system conditions are healthy but the time is within the quiet window.
