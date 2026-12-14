# Roadmap milestone rows are forced into a 56px box, clipping the two-line tile at larger text scales

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-081658-53a80995/planner_populated_roadmaps_en_375_light.png (375px phone)
Source:
- lib/features/planner/presentation/widgets/roadmap_card.dart (RoadmapCard.build, ~line 167)

## Current

Inside each roadmap card, below the milestones divider, every milestone is wrapped as
`SizedBox(height: 56, child: CheckboxListTile(title: ..., subtitle: ..., ...))`.
A two-line `CheckboxListTile` (title + subtitle) has a Material target height of 72dp
(64dp when `dense`) - see `_RenderListTile._defaultTileHeight`. The hard 56dp box
overrides that target height, so:
- even at 1.0x the title/subtitle column is positioned for a 72dp tile and the 48dp
  checkbox is vertically centered for 72dp, so the row is bottom-heavy and the checkbox
  is clipped by the 56dp box,
- the subtitle is declared `maxLines: 2`, but at the app-supported 1.5x/2.0x text scales
  (planner goldens are exported at both) the title + subtitle + padding exceed 56dp and
  the tile content overflows/clips,
- the `es` locale is the tightest because milestone topic names in the subtitle are longer.

This is the roadmap counterpart of the already-filed daily topic row issue
`sk-vis-plan-daily-topic-row-fixed-48-height` (same fixed-height-around-a-ListTile pattern,
different widget).

## Proposed

Widget-level fix in `RoadmapCard.build`:
- Remove the `SizedBox(height: 56)` and let `CheckboxListTile` size itself, or
- if a compact row is desired, use a `ConstrainedBox(constraints: BoxConstraints(minHeight: 56))`
  (minimum, never maximum) together with `dense: true` / `visualDensity: VisualDensity.compact`
  instead of a fixed height.

Keep the existing `title` styling and the subtitle's `maxLines: 2` + `TextOverflow.ellipsis`.
No changes to the timeline or header rows of the card.

## Acceptance

- [ ] Phone 375px: milestone title and up to two subtitle lines are fully visible in `en` and `es` at 1.0x and 2.0x text scale; no RenderFlex overflow in the test log
- [ ] Desktop 1200px+: milestone rows keep a consistent height with no clipped text and no unnecessary dead vertical space
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
