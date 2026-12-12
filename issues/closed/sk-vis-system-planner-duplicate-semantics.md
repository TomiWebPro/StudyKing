# Planner tabs and Generate Plan button are announced twice by screen readers

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-090403-55663483/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-090403-55663483/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-090403-55663483/planner_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-090403-55663483/planner_screen_en_1200x2.0_light.png (1200px, text scale 2.0)
Source:
- lib/features/planner/presentation/planner_screen.dart (PlannerScreen, TabBar tabs, ~lines 338–355)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (Semantics around Generate Plan button, ~lines 500–512)

## Current
Every interactive control in the planner is wrapped in a `Semantics(label: …)` that repeats the label its child already exposes. Each `Tab(text: …)` is wrapped in `Semantics(label: <same text>)`; `TabBar` merges tab semantics, and Flutter concatenates merged labels with a newline, so a reader announces e.g. "Study Planner, Study Planner, Tab 1 of 3, selected". The Generate Plan `FilledButton.icon` is likewise wrapped in `Semantics(button: true, label: <same text>)` although the button already exposes its `Text` as label and its button role → "Generate Plan, Generate Plan, button" (same in es: "Plan de estudio, Plan de estudio…").

## Proposed
Widget-level change: delete the redundant `Semantics` wrappers around `Tab` and around the Generate Plan button in the two files. `Tab`/`TabBar` already provide label, selected state and tab role; `FilledButton` already provides label and button role. If a different spoken label is genuinely wanted, use `Semantics(container: true, excludeSemantics: true, label: …)` instead of stacking a second label. Do not change the visible text.

## Acceptance
- [ ] Phone 375px: screen reader (SemanticsTester) announces each tab once ("Study Planner, Tab 1 of 3") and the Generate button once ("Generate Plan, button"), en and es
- [ ] Desktop 1200px+: same single announcements, including at text scale 2.0
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
