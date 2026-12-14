# Daily plan topic row: 48dp box clamps a 72dp two-line ListTile, subtitle and action button paint outside the row

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-064108-5f3a7d30/planner_populated_schedule_en_375_light.png (375px phone)
- build/screenshots/20261214-064108-5f3a7d30/planner_populated_schedule_es_375_light.png (375px phone, es)
- build/screenshots/20261214-064108-5f3a7d30/planner_populated_schedule_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/daily_plan_card.dart (DailyPlanCard priority-topic ListTile, ~lines 103-105)

## Current
Each priority topic in a day card is `SizedBox(height: 48, child: ListTile(title, subtitle, trailing IconButton))`. A two-line ListTile lays its children out for Material's 72dp default tile height; the tight 48dp constraint only clamps the *reported* size (`list_tile.dart` positions the title/subtitle/leading/trailing from the 72dp tile height, then `constraints.constrain(tileSize)` shrinks the box). As a result the subtitle and the 48dp trailing button paint roughly 24dp below the row's reserved height - into the card's 12dp bottom padding and the gap before the next card - and the leading school icon is not centred against the title. At 1.5x/2.0x text the intrinsic subtitle line alone is ~28dp, so the overlap grows further.

## Proposed
Widget-level change in `daily_plan_card.dart`: drop the fixed height and keep only a minimum, e.g. `ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: ListTile(contentPadding: EdgeInsets.zero, ...))` (ListTile already meets the 48dp tap target on its own). Do not change the content, icon or action wiring.

## Acceptance
- [ ] Phone 375px: nothing from the topic row paints outside its own bounds; the subtitle bottom stays above the card padding and the trailing button is vertically centred against the row in en and es
- [ ] Desktop 1200px+: same, row height follows content (>= 72dp at 1.0x) with no overlap into the next card
- [ ] At 2.0x text the row grows instead of overlapping (no RenderFlex/ListTile overflow in the golden or widget tests)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
