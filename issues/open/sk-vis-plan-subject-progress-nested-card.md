# Subject Progress: a Card nested inside an identical Card repeats the subject name and flattens hierarchy

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-031246-2da906a7/planner_populated_summary_en_375_light.png (375px phone)
- build/screenshots/20261214-031246-2da906a7/planner_populated_summary_es_375_light.png (375px phone, es)
- build/screenshots/20261214-031246-2da906a7/planner_populated_summary_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/subject_progress_tabs.dart (SubjectProgressTabs.build: outer Card > Padding(12) > ListTile + SyllabusProgressCard, ~lines 49-87)
- lib/features/planner/presentation/widgets/syllabus_progress_card.dart (_buildContent: inner Card with "{subjectTitle} {syllabusLabel}" header, ~lines 125-150)
- lib/core/theme/app_theme.dart (cardTheme: elevation 0, same fill for every Card, outlineVariant border, ~lines 252-263)

## Current
Each subject is rendered as an outer `Card` (12 px padding) containing a `ListTile` with the subject avatar/name, and directly under it `SyllabusProgressCard` - which is itself a `Card` with the *identical* theme fill (`surfaceContainerLowest` in light) and the same 1 px `outlineVariant` border. Visually this reads as a card-in-card: only the 1 px inner border and 12 px of dead padding distinguish the two surfaces, and the subject title appears twice - once in the ListTile ("Mathematics") and again as the inner card's header ("Mathematics Syllabus"). At 375 px this wastes vertical space and flattens the hierarchy (subject > syllabus content becomes subject box > identical subject box).

## Proposed
Widget-level change:
- Add an `embedded` (or `showCardChrome: false`) flag to `SyllabusProgressCard`. When true, render its content with `Padding(ResponsiveUtils.cardPadding(context))` but **no** inner `Card`, and drop the repeated "{subjectTitle} {syllabusLabel}" header row (keep the leading icon, mastered count and percent).
- `SubjectProgressTabs` passes `embedded: true`, so each subject is exactly one card: ListTile header + syllabus stats inside it.
- If intentional visual nesting is preferred instead, give the inner card a distinct nested surface (e.g. `surfaceContainerHigh`) and remove the duplicated title - but the single-card version is the smaller change.

## Acceptance
- [ ] Phone 375px: one card border per subject; the subject name appears exactly once; inner content left edge aligns with the ListTile text; no 12px dead inset; mastered count and percent still visible
- [ ] Desktop 1200px+: same structure with 20px card padding; no double border and no duplicated header
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
