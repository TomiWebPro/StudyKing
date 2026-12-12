# Generate Plan CTA uses the calendar glyph, colliding with the Calendar tab next to it

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_dark.png (375px phone, es, dark)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200x2.0_light.png (1200px, text scale 2.0)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (Generate Plan `FilledButton.icon`, icon at ~line 507)
- lib/features/planner/presentation/planner_screen.dart (Calendar tab empty-state icon `Icons.calendar_month` ~line 383; "Create Study Plan" CTA `Icons.auto_awesome` ~line 397)

## Current
On the Study tab the primary CTA renders a calendar glyph immediately before "Generate Plan" (measured at 375px: glyph ~15dp wide starting ~29dp from the left edge, label starts ~54dp; identical at 1200px and at 2.0x). The same screen already uses the calendar metaphor for the Calendar tab (`Icons.calendar_month` in that tab's empty state), and the "Create Study Plan" CTA that navigates *to* this tab uses `Icons.auto_awesome`. So the button that actually generates a plan reads as "open calendar", and the same create-plan action is drawn with two different glyphs in one screen.

## Proposed
Widget-level fix in `study_plan_tab.dart`: replace `const Icon(Icons.calendar_today)` on the Generate Plan button with `const Icon(Icons.auto_awesome)` so it matches the create-plan CTA at `planner_screen.dart:397` (use `Icons.play_arrow`/`Icons.bolt` instead if the intent is "start generating"). Keep the existing loader swap while `state.isGenerating`. No layout change: the glyph sits in the same 18dp icon slot, so the intrinsic button width stays ~157dp (already tracked separately in `sk-vis-plan-planner-generate-button-width`).

## Acceptance
- [ ] Phone 375px: the Study tab Generate Plan CTA shows the same glyph as the create-plan empty-state CTA (`auto_awesome`); no calendar glyph remains on that button in en or es, light or dark
- [ ] Desktop 1200px+: the same glyph is rendered at 1.0x/1.5x/2.0x text scales and the button does not grow beyond its current intrinsic width
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
