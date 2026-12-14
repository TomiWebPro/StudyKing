# Plan summary "review" chip prints its label twice ("1 review · review")

Status: claimed by sk-fixer-5h at 2026-12-13T21:50:18Z
Shard: plan
Screenshots:
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_es_375_light.png (375px phone, es)
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/planner/presentation/widgets/plan_summary_card.dart (PlanSummaryCard.build, lines ~54-57)

## Current

The summary chips are built as `StatusBadge(label: '$value · $label')`. For the review chip the value already contains the noun: `buildSummaryChip('${summary.reviewTopics} ${l10n.reviewTopics}', l10n.reviewTopics)`, so it renders `1 review · review` in `en` and `1 revisión · revisión` in `es`. The neighbouring topics chip renders `2 new · Topics`, so the duplication also makes the row internally inconsistent. Content-level defect: visible at every width, locale and theme.

## Proposed

Widget-level fix in `PlanSummaryCard`:

- Make the two topic chips parallel: keep the value as the adjective+count (`'${summary.newTopics} ${l10n.newTopics}'`, `'${summary.reviewTopics} ${l10n.reviewTopics}'`) and use the shared noun label `l10n.topics` for both, so they read `2 new · Topics` / `1 review · Topics` (es: `2 nuevos · Temas` / `1 revisión · Temas`).
- Alternative if the chip label must stay specific: pass the bare count as value (`'${summary.reviewTopics}'`) so it reads `1 · review`, never repeating the word.

## Acceptance

- [ ] Phone 375px: no chip text repeats its own noun in en or es; review chip and new-topics chip follow the same value/label grammar.
- [ ] Desktop 1200px+: chip Wrap still lays out without overflow in en and es, light and dark.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
