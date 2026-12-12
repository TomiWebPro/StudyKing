# Planner tab labels clip mid-word in Spanish at phone width
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z (took over from codex-vis-fixes, stale)
Shard: plan
Screenshots:
- build/screenshots/20261211-073342-284d9552/planner_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/planner_screen_es_375_dark.png (375px phone, dark)
- build/screenshots/20261211-073342-284d9552/planner_screen_en_375_light.png (375px phone, reference)
- build/screenshots/20261211-073342-284d9552/planner_screen_es_768_light.png (768px tablet, reference)
Source:
- lib/features/planner/presentation/planner_screen.dart (PlannerScreen AppBar `bottom: TabBar`, ~line 323)
- lib/l10n/app_es.arb (`studyPlanner` ~line 19, `roadmaps` ~line 3367)

## Current
At 375px in Spanish the tab bar shows "Planificador d" and "Rutas de apre": the first and third labels are cut mid-word ("Planificador de Estudio", "Rutas de aprendizaje") with no ellipsis and no way to read the rest. The English 375px render ("Study Planner / Calendar / Roadmaps") and every 768px+ Spanish render show the labels in full, so this is specific to the narrow phone layout, where each of the three fixed-width tabs gets ~125px.

## Proposed
Make the TabBar adaptive instead of always `TabBar.fill`:
- In `PlannerScreen.build`, compute `final compact = ResponsiveUtils.breakpointOf(context).isMobile;`
- Set `isScrollable: compact` and `tabAlignment: compact ? TabAlignment.start : TabAlignment.fill` on the `TabBar` (keep the existing `Tab` labels and semantics).

Desktop keeps today's evenly spread tabs; phones get a scrollable tab bar so the full Spanish labels are readable. Widget-level change in `planner_screen.dart`; no l10n copy change needed. (If scrolling is not wanted, the alternative is shortening the es strings, e.g. "Plan de estudio" / "Rutas", which does change copy.)

## Acceptance
- [ ] Phone 375px: in both `en` and `es` every tab label ("Study Planner"/"Planificador de Estudio", "Calendar"/"Calendario", "Roadmaps"/"Rutas de aprendizaje") is fully readable with no clipped word (horizontal scrolling is acceptable)
- [ ] Desktop 1200px+: all three tabs still shown, evenly spread, unchanged from today
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
