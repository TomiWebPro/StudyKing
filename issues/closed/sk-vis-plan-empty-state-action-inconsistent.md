# Calendar and Roadmaps tabs use two different empty-state action patterns

Status: claimed by codex at 2026-12-12T19:15:42Z
Shard: plan
Screenshots:
- build/screenshots/20261212-135556-15b9e6d2/planner_calendar_en_375_light.png (375px phone)
- build/screenshots/20261212-135556-15b9e6d2/planner_roadmaps_en_375_light.png (375px phone)
- build/screenshots/20261212-135556-15b9e6d2/planner_roadmaps_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-135556-15b9e6d2/planner_calendar_es_375_light.png (375px phone, es)
Source:
- lib/features/planner/presentation/planner_screen.dart (calendar no-plan empty state with action, ~lines 370-376)
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (top CTA ~lines 43-53; empty state without action ~lines 69-76)

## Current

Both tabs are empty in this run, but they resolve it differently. The Calendar tab's empty state is `EmptyStateWidget(icon, title, actionLabel: createStudyPlan, actionIcon: auto_awesome, onAction: ...)` - the primary action sits inside the message block. The Roadmaps tab instead pins a full-width `FilledButton.icon` ("Create roadmap") above the content and then shows `EmptyStateWidget(icon, title, subtitle)` with no action at all; the button stays there even when roadmaps exist. So the same screen presents the same "nothing here yet, create one" situation with the action in two different places (and one empty state has a subtitle while the other has an action).

## Proposed

Screen/widget-level consistency fix:
- In `RoadmapsTab`, when `state.roadmaps.isEmpty`, pass the create action into the empty state (`actionLabel: l10n.createRoadmap`, `actionIcon: Icons.add_road`, `onAction: () => onCreateRoadmap()`) and hide the top full-width CTA; keep the top CTA only when the list is non-empty.
- Keep the Calendar tab's existing action-in-empty-state pattern as the reference.

## Acceptance

- [ ] Phone 375px: empty Roadmaps tab shows exactly one primary CTA, inside the empty state, en and es
- [ ] Desktop 1200px+: same, action stays with the empty-state message; non-empty Roadmaps still shows the top CTA
- [ ] Calendar tab empty state unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (l10n keys only, no hardcoded strings)
