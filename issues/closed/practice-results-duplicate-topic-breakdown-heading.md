# Practice results screen renders two "Topic Breakdown" headings; manual/AI section mislabeled

**Severity:** minor
**Affected area:** Practice — `lib/features/practice/presentation/screens/practice_results_screen.dart`
**Reported by:** codebase audit

## Description

`PracticeResultsScreen.build` renders an `l10n.topicBreakdown` header above the per-topic accuracy rows, and `_buildManualAiBreakdown` renders the **same** `l10n.topicBreakdown` header above the manual-vs-AI-generated answer rows. Whenever a session has both a non-empty topic breakdown and non-empty review questions, the screen shows the "Topic Breakdown" ("Desglose por Tema" in es) heading twice, and the second one wrongly labels the manual/AI source breakdown. This is a real UI defect (duplicate + incorrect label), not a missing feature.

## Steps to reproduce

1. Complete a practice session that includes review (mistake) questions drawn from both manual and AI-generated sources, and whose questions span more than one topic.
2. Open the session results screen.
3. Observe two "Topic Breakdown" headings; the second heads a list of "Manual" / "AI generated" rows.

## Expected vs Actual

- **Expected:** one "Topic Breakdown" heading (for the per-topic rows); the manual/AI section headed by a distinct, accurate label (e.g. an "answer source" label).
- **Actual:** `l10n.topicBreakdown` is used for both sections, producing a duplicated heading and a mislabeled section.

## Code analysis

- `lib/features/practice/presentation/screens/practice_results_screen.dart:79-91` — `if (topicBreakdown.isNotEmpty) ...[ Text(l10n.topicBreakdown, ...), ...topicBreakdown.entries.map(...) ]` (header at line 82).
- `lib/features/practice/presentation/screens/practice_results_screen.dart:92-96` — `if (reviewQuestions != null && reviewQuestions!.isNotEmpty) ... _buildManualAiBreakdown(context)`.
- `lib/features/practice/presentation/screens/practice_results_screen.dart:219-238` — `_buildManualAiBreakdown` starts with `Text(l10n.topicBreakdown, ...)` (line 224) above the `l10n.manual` / `l10n.aiGenerated` rows — wrong key for this section.
- `lib/l10n/app_en.arb:392` / `lib/l10n/app_es.arb:392` — `topicBreakdown` = "Topic Breakdown" / "Desglose por Tema", confirming both headers render identical localized text.

## Suggested approach

1. Replace the header at line 224 with a label that describes the manual/AI source split. If no suitable l10n key exists, add one (e.g. `answerSourceBreakdown`: "Answer Source" / "Origen de las Respuestas") to `app_en.arb` + `app_es.arb` and regenerate l10n — keeping 100% key parity per `scripts/check_i18n_coverage.sh`.
2. Verify with `flutter analyze`, the l10n coverage script, and existing practice results tests.
