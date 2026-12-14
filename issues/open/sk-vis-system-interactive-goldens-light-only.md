# Interactive goldens (mentor conversation/retry/upcoming, populated planner tabs) are light-theme and 1x only

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-024214-88de2320/mentor_conversation_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/mentor_conversation_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261213-024214-88de2320/mentor_retry_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/mentor_upcoming_es_375_light.png (375px phone, es)
- build/screenshots/20261213-024214-88de2320/planner_populated_summary_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/planner_populated_calendar_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261213-024214-88de2320/planner_populated_roadmaps_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/planner_populated_progress_es_375_light.png (375px phone, es)
Source:
- test/helpers/visual_goldens.dart (interactiveGoldens, ~lines 124-162; `buildGoldenPath(name, locale, size, ThemeMode.light)` ~line 157)
- test/features/mentor/presentation/mentor_screen_golden_test.dart (interactiveGoldens for mentor_conversation/mentor_retry/mentor_upcoming, ~lines 122-185)
- test/features/planner/presentation/planner_screen_golden_test.dart (interactiveGoldens for planner_populated_*, ~lines 276-324)

## Current
Every interactive golden is captured through `interactiveGoldens`, which hardcodes `ThemeMode.light` and text scale 1: the 32 files in this run for `mentor_conversation`, `mentor_retry`, `mentor_upcoming` and the five `planner_populated_*` states are all `_light` with no `x1.5`/`x2.0` cell (e.g. `mentor_conversation_en_375_light.png` exists, `mentor_conversation_en_375_dark.png` and `..._375x2.0_light.png` do not). These are the only goldens of populated, post-interaction content - a long tutor reply, the retry banner, the upcoming-lesson row, and the calendar/schedule/roadmap/summary/progress planner tabs - and they are exactly the layouts with the most text per surface. Dark mode is a first-class app mode and 2x text is where this project has repeatedly found clipping, yet no interactive surface is ever rendered in either configuration, so a dark-theme contrast regression or a 2x overflow in these five planner tabs or the mentor chat would be invisible to the whole suite.

## Proposed
Test-level change in `interactiveGoldens` (no production UI change by itself):
- Give `interactiveGoldens` a `modes`/`scales` parameter (default `[ThemeMode.light]`, `[1]`) and pass `mode`/`scale` through the MaterialApp builder instead of the hardcoded `ThemeMode.light`.
- For each interactive golden render at minimum: phone 375, en+es, light+dark at 1x, plus light 2.0x. Keep the existing 1200px 1x light cells as the desktop baseline; add 1200px dark for the planner tabs.
- Assert that each dark/2x PNG differs from its 1x light counterpart (same guard `visualMatrix` uses for x1.0), so a fixture that silently falls back to the default theme fails.
- Fix whatever the new cells reveal in the mentor chat list/retry banner or the planner calendar/roadmap/schedule cards.

## Acceptance
- [ ] Phone 375px: `mentor_conversation`, `mentor_retry`, `mentor_upcoming` and all five `planner_populated_*` states have dark-theme PNGs (en+es) and a 2.0x light PNG, each asserted different from its 1x light counterpart
- [ ] Desktop 1200px+: dark-theme cells exist for the planner tabs and the mentor conversation, and render without clipped or overlapping text
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)


## Gate verdict

**BLOCKED.** The desktop acceptance requires text to render without clipping. In `test/goldens/planner_populated_schedule_en_1200_dark.png`, the Plan tab bar cuts through `Daily pace` and `1h/day`. In `test/goldens/planner_populated_schedule_es_1200_dark.png`, it cuts through `Ritmo diario` and `1h/día`. The schedule setup at `test/features/planner/presentation/planner_screen_golden_test.dart:302–320` scrolls to the schedule heading and checks that widgets exist. It leaves the preceding pace row partly outside the scroll viewport.

Adjust the desktop schedule fixture's final scroll offset so the viewport starts in the gap above the pace row. Assert that the pace row and schedule heading are fully within the viewport, then regenerate the en/es desktop schedule baselines and inspect the new captures.

`flutter analyze` reported `No issues found!`. All 87 Mentor and Planner golden tests and all 335 affected widget tests passed. All 44 required dark or 2x PNGs exist and differ from their 1x light counterparts.

The mandated `git add lib test` would also stage unrelated changes, including `lib/core/data/hive_type_ids.dart`, `lib/core/data/legacy_type_30.dart`, and `test/core/data/adapter_typeid_test.dart`. Present the next review with only this issue's patch in `lib/` and `test/` while preserving the other work separately.
