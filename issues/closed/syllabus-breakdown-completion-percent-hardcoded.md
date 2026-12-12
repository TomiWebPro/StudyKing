# Syllabus breakdown card renders completion percent with hardcoded '%' instead of formatPercent
Status: claimed by ling-agent at 2026-10-11T21:42:54Z

**Severity:** minor
**Affected area:** Dashboard UI — `lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart`
**Reported by:** codebase audit

## Description

The card renders the same syllabus-completion value twice: once correctly, once in violation of the AGENTS.md i18n/number-formatting convention:

- **Line 67 (correct):** `formatPercent(completion * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)` — locale-aware.
- **Line 93-94 (violation):** `_metric(context, l10n.syllabusCompletion, '${(completion * 100).round()}%')` — hardcoded `'%'` suffix appended to a `.round()` integer, bypassing the locale-aware helpers.

The sibling accuracy metric in the same `Wrap` (line 98) also uses `formatPercent`, so line 94 is inconsistent with the rest of the file. AGENTS.md: *"Never use `toStringAsFixed()` for user-facing numeric displays… use the locale-aware helpers… `formatPercent(value, localeName, …)` — percentages."* A hardcoded `'%'` suffix ignores locale-specific percent formatting (symbol spacing/position, e.g. `"75 %"` in Swedish/Czech, RTL placement in Arabic), which `NumberFormat.percentPattern(localeName)` handles.

## Steps to reproduce

1. Open the dashboard with a subject that has partial syllabus completion.
2. Compare the header completion figure (line 67, localized) with the "Syllabus completion" metric tile (line 94, hardcoded `%`).

**Expected vs Actual**

- **Expected:** the metric tile uses `formatPercent(completion * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)`, identical to the header at line 67.
- **Actual:** the tile interpolates `'${(completion * 100).round()}%'` directly; the `%` is hardcoded and the number is not passed through the locale-aware formatter.

## Code analysis

- `lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart:93-94` — the offending `_metric(..., '${(completion * 100).round()}%')`.
- `lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart:66-73` — the same `completion` value rendered correctly via `formatPercent` in the header.
- `lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart:95-100` — sibling `accuracy` metric also uses `formatPercent` (reference implementation).
- `lib/core/utils/number_format_utils.dart:18-28` — `formatPercent` helper the convention mandates.
- The two currently-supported locales (`en`, `es`) happen to render integer percents identically, which is why this slips past visual QA; it becomes a real display defect the moment a locale with different percent formatting is added, and it already violates the binding convention.

## Suggested approach

Replace line 94 with `formatPercent(completion * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)` (same arguments as line 67). Add a widget test that pumps the card and asserts the completion metric text equals the localized `formatPercent` output (and not a hardcoded `'%'`-suffixed string).
