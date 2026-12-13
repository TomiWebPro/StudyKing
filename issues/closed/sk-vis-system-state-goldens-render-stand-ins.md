# State goldens render generic stand-ins instead of the screens' real empty/loading states

Status: claimed by codex at 2026-12-12T19:21:48Z
Shard: system
Screenshots:
- build/screenshots/20261212-124500-a987b18c/dashboard_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-124500-a987b18c/mentor_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-124500-a987b18c/planner_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-124500-a987b18c/tutor_empty_en_375_light.png (375px phone)
Source:
- test/features/visual_states_golden_test.dart (`_surface()`, ~lines 87-178)
- lib/features/dashboard/presentation/dashboard_screen.dart (loading branch, ~line 714)
- lib/features/mentor/presentation/mentor_screen.dart (`_buildEmptyState`, ~lines 984-1016)
- lib/core/widgets/loading_indicator.dart (`CardListSkeleton` default heights, ~line 54)

## Current
The `<screen>_empty` / `<screen>_loading` PNGs are a component gallery, not the screens' states, so they cannot catch a regression in the real layouts:

- `dashboard_loading_en_375_light.png` shows six identical 88dp skeleton bars (`CardListSkeleton()` defaults), but the production dashboard loading state renders `CardListSkeleton(heights: [150, 260, 88, 88])` (dashboard_screen.dart:714). The golden never exercises the real skeleton proportions.
- `mentor_empty_en_375_light.png` shows `EmptyStateWidget(icon: auto_awesome, title: mentorGreeting)` with no footer, while the production `_buildEmptyState` uses `title: mentorSubtitle` plus a `Wrap` of three `ActionChip`s (Schedule / Progress / Topics). The PNG therefore misses the chips entirely, and its title differs.
- `planner_empty_en_375_light.png` and `tutor_empty_en_375_light.png` likewise show the generic shared widget ("No plan for today", "No Active Session") rather than those screens' own empty branches.

Only the practice and dashboard-review-card branches use production widgets, so a regression such as a chip overflowing at 375px or an empty-state CTA disappearing would not appear in any golden of this run.

## Proposed
Test-level change, no production UI change (same intent as the earlier state-matrix issue):
- Drive each state through its host screen with fakes that return empty lists / `Result.failure` / a never-completing future, so the golden captures the real composition.
- Where a full host screen is too heavy, reuse the screen's own production widget and parameters (e.g. dashboard's `[150, 260, 88, 88]` skeleton; mentor's `_buildEmptyState` via a public wrapper or by extracting the welcome into a testable widget) instead of re-declaring a generic surface in the test.
- Keep the generic shared-widget gallery as a separate golden family if it is still useful, rather than labelling it with screen names.

## Acceptance
- [ ] Phone 375px: `dashboard_loading` renders the production `[150, 260, 88, 88]` skeleton (or the whole `DashboardScreen` loading state), and `mentor_empty` shows the welcome title plus all three feature chips, in `en` and `es`.
- [ ] Desktop 1200px+: the same states render without overflow.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
