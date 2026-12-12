# Roadmaps empty state uses the goal-input hint as its subtitle

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: plan
Screenshots:
- build/screenshots/20261212-040509-ad45acb0/planner_roadmaps_en_375_light.png (375px phone)
- build/screenshots/20261212-040509-ad45acb0/planner_roadmaps_es_375_light.png (375px phone, es)
- build/screenshots/20261212-040509-ad45acb0/planner_roadmaps_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (RoadmapsTab empty branch, ~lines 62-66)
- lib/l10n/app_en.arb / lib/l10n/app_es.arb (roadmapGoalHint, ~line 3486; noRoadmapsYet, ~line 3519)

## Current

The Roadmaps tab empty state renders `EmptyStateWidget(icon: Icons.map, title: l10n.noRoadmapsYet, subtitle: l10n.roadmapGoalHint)`. On every size and locale that reads as:

- en: "No roadmaps yet" / "e.g., I want to learn Python in 90 days"
- es: "Aún no hay roadmaps" / "p. ej., Quiero aprender Python en 90 días"

`roadmapGoalHint` is the hint text of the *Goal* field inside the create-roadmap dialog, so the empty state shows an example of input that cannot be entered on this screen, and the same sentence is then repeated when the user opens the dialog. Nothing in the empty state explains what a roadmap is or what the user should do next beyond the separate "Create Roadmap" button above it.

## Proposed

Copy-only change, widget-level in `roadmaps_tab.dart`:

- Add a dedicated key, e.g. `roadmapEmptySubtitle`, to both `app_en.arb` and `app_es.arb` (en: "Break a goal into milestones and track your progress week by week"; es: "Divide un objetivo en hitos y sigue tu progreso semana a semana") and pass that as `subtitle`.
- Keep `roadmapGoalHint` only as the Goal field hint in `_showCreateRoadmapDialog`.
- Do not change the icon, the "Create Roadmap" CTA, or the layout.

## Acceptance

- [ ] Phone 375px (en and es): empty state shows the explanatory subtitle; the "e.g., ..." hint no longer appears on the Roadmaps tab
- [ ] Desktop 1200px+: same subtitle, no layout shift beyond the text change
- [ ] The create-roadmap dialog's Goal field still shows `roadmapGoalHint`
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (new key added to both ARB files and regenerated with gen-l10n)
