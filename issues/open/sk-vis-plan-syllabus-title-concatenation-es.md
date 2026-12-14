# Syllabus card title concatenates subject + capitalised label: "Física Plan de estudios" in es

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-064108-5f3a7d30/planner_populated_summary_es_375_light.png (375px phone, es)
- build/screenshots/20261214-064108-5f3a7d30/planner_populated_summary_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261214-064108-5f3a7d30/planner_populated_summary_en_375_light.png (375px phone, en - reference)
Source:
- lib/features/planner/presentation/widgets/syllabus_progress_card.dart (card header Row, ~line 142)
- lib/l10n/app_es.arb (syllabusLabel = "Plan de estudios", line 1667)

## Current
The header text is `'${goal.subjectTitle} ${l10n.syllabusLabel}'`. In Spanish that renders "Física Plan de estudios": the required "de" is missing, the noun is capitalised mid-phrase, and the word order is the English calque. English happens to read acceptably ("Physics Syllabus"), which is why the bug is es-only. It shows at both 375px and 1200px in the summary state.

## Proposed
Add one parameterised ICU message instead of concatenating a field label:
- `app_en.arb`: `"subjectSyllabus": "{subject} syllabus"`
- `app_es.arb`: `"subjectSyllabus": "Plan de estudios de {subject}"`
Then in the card: `goal.subjectTitle.isNotEmpty ? l10n.subjectSyllabus(goal.subjectTitle) : l10n.syllabusLabel`, and regenerate localizations with the project's `gen_l10n` flow. Keep the existing titleSmall/emphasis style.

## Acceptance
- [ ] Phone 375px: es shows "Plan de estudios de Física" (no ellipsis; at most 2 lines at 2.0x), en shows "Physics syllabus"; no subject-less fallback regression
- [ ] Desktop 1200px+: the same string, left-aligned, no truncation in en or es
- [ ] No other site concatenates a capitalised `syllabusLabel` after a subject name (grep)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (i18n rules, Riverpod overrides, hand-written fakes)
