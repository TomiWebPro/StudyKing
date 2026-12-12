# Screen titles are printed twice: AppBar title repeats in content (Planner tab and Mentor empty state)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/planner_screen.dart (AppBar title ~line 281; first Tab ~lines 342-345)
- lib/features/mentor/presentation/mentor_screen.dart (AppBar title ~line 762; empty-state headline ~lines 1056-1058)

## Current
On the planner, the AppBar reads "Study Planner" and the first, selected tab directly underneath reads "Study Planner" again (es: "Planificador de Estudio" twice). On the mentor screen, the AppBar reads "AI Mentor" and the empty state shows a large "AI Mentor" headline centered just below it (es: "Mentor IA" twice). Both screens present the same string twice in the first viewport, which flattens the hierarchy and wastes vertical space.

## Proposed
- Planner (widget-level): give the first tab its own label instead of reusing `l10n.studyPlanner`. Add a new ARB key, e.g. `plannerTabPlan` (en: "Plan", es: "Plan") or `plannerTabOverview` (en: "Overview", es: "Resumen"), use it for the `Tab` and its `Semantics` label, and run `flutter gen-l10n`.
- Mentor (widget-level): drop the duplicated headline `Text(l10n.mentorGreeting, style: titleLarge)` from `_buildEmptyState`; keep the sparkle icon and the `mentorSubtitle` line (or promote the subtitle to `titleMedium`). The AppBar already identifies the screen.

## Acceptance
- [ ] Phone 375px: each screen shows its title once; no tab label clips in en or es
- [ ] Desktop 1200px+: each screen shows its title once; tab row still readable in es
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules; new strings in both ARB files)
