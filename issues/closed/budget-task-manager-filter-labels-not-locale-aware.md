# LlmTaskManagerScreen category filter dropdown uses hardcoded English and raw taskType strings instead of localized PrepCategory labels

Status: claimed by tomi@Automation:pid4011908 at 2026-10-17T22:53:43Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel) — the
existing task-manager portal is the UI, extended with **category filters** and budget bars."

`docs/vision_next_term.md` §4.4 (Acceptance criteria):
> "Student can halve PDF-parsing spend and see variant/plan prep continue within caps
(widget test on settings + service test on enforcement)."

`AGENTS.md` §i18n / Number Formatting Conventions:
> "All helpers accept `localeName` (from `AppLocalizations.of(context)!.localeName`) so they
render correctly for every locale."

## Closeness: DRIFTING

The `LlmTaskManagerScreen` already has budget bars grouped by `PrepCategory` with
localized labels (`_prepCategoryLabel` → `l10n.prepCategoryPdfIngestion` etc.), and a
token-allocation row showing the prep-vs-live ratio. However, the **category filter
dropdown** in the app bar still uses hardcoded English strings and raw taskType strings:

- `'All types'` is hardcoded instead of `l10n.allTypes` (the ARB key already exists).
- `'Filter'` label is hardcoded.
- Each distinct `LlmTask.taskType` is rendered as a raw string (e.g. `'pdf_ingestion'`,
  `'question_variants'`) instead of the localized PrepCategory label (e.g.
  `'PDF → Knowledge base'`, `'Question bank expansion'`).

A Spanish-speaking student filtering the task list sees `'pdf_ingestion'` instead of
`'PDF → Base de conocimiento'`, contradicting the i18n convention that locale-aware
displays must use `AppLocalizations` helpers for every user-facing string.

## Severity

Minor — purely visual/i18n, but directly violates the AGENTS.md i18n convention and
breaks the vision §4.2 "category filters" promise for non-English locales.

## Affected area

- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart` — lines 712-748:
  `_TaskTypeFilterDropdown` uses hardcoded `'All types'` and raw `taskType` strings as
  `DropdownMenuEntry.label`.
- `lib/core/services/prep_budget.dart` — `PrepCategory` enum has no reverse lookup from
  `taskTypeKey` to `PrepCategory`, so the screen cannot map a taskType string to the
  correct localized label.
- `lib/l10n/app_en.arb` / `app_es.arb` — `allTypes` key exists but `Filter` label key
  does not exist.

## Description

1. The `_TaskTypeFilterDropdown` widget (lines 712-748) builds dropdown entries with:
   - `const DropdownMenuEntry(value: 'all', label: 'All types')` — hardcoded English.
   - `DropdownMenuEntry(value: t, label: t)` — raw taskType string as label.
2. The `L10n` already provides `allTypes` → "All types" / "Todos los tipos" and
   `prepCategory*` keys for each PrepCategory.
3. `PrepCategory` has no `fromTaskTypeKey` method to map a taskType string back to a
   `PrepCategory` value, which the label helper needs.
4. The `'Filter'` label is hardcoded `const Text('Filter')` with no l10n key.
5. The `settings_screen.dart` line 2313 has a `use_build_context_synchronously` lint
   warning that blocks zero-analysis-warnings goal (noted during analysis).

## Student impact

A Spanish-speaking student opens the LLM Task Manager, taps the filter dropdown, and sees
raw strings like `'pdf_ingestion'`, `'question_variants'`, `'All types'` instead of
localized labels. This makes the category filter confusing and inconsistent with the
localized budget bars shown below, directly contradicting the i18n conventions in
`AGENTS.md`.

## Steps to reproduce (real student journey)

1. Student switches app locale to Spanish (Profile → Language → Español).
2. Student navigates to Settings → LLM Task Manager.
3. Student taps the filter dropdown in the app bar.
4. The dropdown shows raw strings (`'pdf_ingestion'`, `'All types'`) instead of
   localized labels (`'PDF → Base de conocimiento'`, `'Todos los tipos'`).

## Expected per vision vs Actual

- **Expected:** The category filter dropdown shows localized labels for each prep category
  (e.g. "PDF → Knowledge base" in English, "PDF → Base de conocimiento" in Spanish)
  using `AppLocalizations` helpers, and the "All types" option uses `l10n.allTypes`.
- **Actual:** The dropdown uses hardcoded English `'All types'` and raw taskType strings
  as labels, ignoring `AppLocalizations` entirely.

## Code analysis (file:line)

- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:734-738` —
  `const DropdownMenuEntry(value: 'all', label: 'All types')` and
  `DropdownMenuEntry(value: t, label: t)` use raw strings.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:742` —
  `label: const Text('Filter')` is hardcoded.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:505-518` —
  `_prepCategoryLabel` exists but is only used for budget bars, not the filter dropdown.
- `lib/core/services/prep_budget.dart:13-43` — `PrepCategory` enum has no reverse lookup.
- `lib/l10n/app_en.arb:6305` — `allTypes` key already exists.
- `lib/l10n/app_en.arb` — no generic `filterLabel` key exists.

## Solidification criteria

1. Add a `PrepCategory? fromTaskTypeKey(String key)` static method to `PrepCategory`
   that maps `'pdf_ingestion'` → `PrepCategory.pdfIngestion`, etc., returning `null` for
   non-prep task types.
2. Add a `_taskTypeLabel(String? taskType, AppLocalizations l10n)` helper in the screen
   that returns localized PrepCategory labels for known taskType keys and the raw
   string for unknown ones.
3. Update `_TaskTypeFilterDropdown` to accept `AppLocalizations` and use localized labels
   (`l10n.allTypes` for the "All" option, PrepCategory labels for known keys).
4. Add a l10n key `taskTypeFilterLabel` → "Filter" / "Filtro" for the dropdown label.
5. Widget test verifies that prep taskType keys render as localized category labels.
6. `flutter analyze` is clean on all touched files (including fixing the
   `use_build_context_synchronously` warning at `settings_screen.dart:2313`).
