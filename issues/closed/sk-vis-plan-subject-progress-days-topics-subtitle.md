# Subject-progress subtitle hand-builds "{days} Days, {topics} Topics"

Status: claimed by sk-fixer-5h at 2026-12-13T21:52:13Z
Shard: plan
Screenshots:
- build/screenshots/20261213-035135-f4211e14/planner_populated_summary_en_375_light.png (375px phone)
- build/screenshots/20261213-035135-f4211e14/planner_populated_summary_es_375_light.png (375px phone, es)
- build/screenshots/20261213-035135-f4211e14/planner_populated_summary_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-035135-f4211e14/planner_populated_summary_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/planner/presentation/widgets/subject_progress_tabs.dart (ListTile subtitle, line ~67)

## Current

The subject card subtitle is built by string concatenation:

`'${goal.targetDays} ${l10n.days}, $uniqueTopicCount ${l10n.topics}'`

`l10n.days`/`l10n.topics` are fixed plural nouns ("Days"/"Topics", "Días"/"Temas"), so the line only happens to read correctly for counts > 1. With one day or one topic it renders "1 Days, 1 Topics" (en) and "1 Días, 1 Temas" (es). The counts are raw integers, so they also bypass the locale-aware number formatting required by AGENTS.md (`formatDecimal`/`formatCompactNumber`) once a plan has 1,000+ days or topics. In the current goldens (3 days / 3 topics) the `es` render shows the English-style title case "3 Días, 3 Temas", which is also inconsistent with the sentence-case used elsewhere in the Spanish UI.

## Proposed

Replace the concatenation with one ICU plural message, added to both `app_en.arb` and `app_es.arb` (and regenerated l10n):

- en: `"daysAndTopics": "{days, plural, =1{1 day} other{{days} days}}, {topics, plural, =1{1 topic} other{{topics} topics}}"` (or keep the current Title Case for the first noun if that is the design language)
- es: `"{days, plural, =1{1 día} other{{days} días}}, {topics, plural, =1{1 tema} other{{topics} temas}}"` - lowercase nouns in Spanish.

Use it directly as the subtitle, and add placeholders with `{"days": {"type": "int"}, "topics": {"type": "int"}}` so ICU plural formats the numbers with the active locale. This is a widget + i18n change only; no screen-level layout changes.

## Acceptance

- [ ] Phone 375px: with 1 day / 1 topic the subtitle reads "1 day, 1 topic" (en) and "1 día, 1 tema" (es); with 3/3 it reads "3 days, 3 topics" / "3 días, 3 temas"
- [ ] Desktop 1200px+: no overflow or wrap changes in en or es, light and dark
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (no hardcoded strings - plural keys added to both arb files, locale-aware number formatting)
