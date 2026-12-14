# Milestone timeline: connector track is nearly invisible in light theme (1.27:1)

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-020428-ce4b800a/planner_populated_roadmaps_en_375_light.png (375px phone)
- build/screenshots/20261214-020428-ce4b800a/planner_populated_roadmaps_es_375_light.png (375px phone, es)
- build/screenshots/20261214-020428-ce4b800a/planner_populated_roadmaps_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/milestone_timeline.dart (MilestoneTimeline._buildTimelineContent, track Container ~lines 27-34)
- lib/core/theme/app_theme.dart (light ColorScheme surfaceContainerHighest 0xFFDBE7E1 ~line 458; outline 0xFF647B76 ~line 459)

## Current
The 4 dp timeline track behind the milestone dots is `surfaceContainerHighest` (#DBE7E1) on the white roadmap card: measured **1.27:1** contrast at 375 px and 1200 px, in both en and es. The milestone dots (primary/error/tertiary) are clearly visible, so the timeline reads as a row of floating pills with no connecting line - the track is the only element that communicates the roadmap's span. WCAG 2.2 §1.4.11 requires ≥3:1 for non-text graphics that convey information.

## Proposed
Widget-level change in `milestone_timeline.dart`: set the track colour to `theme.colorScheme.outline` (#647B76, 4.53:1), or keep `surfaceContainerHighest` and add a 1 px `outline` border. Keep the 4 dp height, the 8 dp top margin, the rounded ends (`AppRadius.mark`) and the dots' 2 dp `surface` border so the dots stay separated from the track.

## Acceptance
- [ ] Phone 375px light: the connector track is continuously visible between the first and last dot; measured contrast ≥3:1 against the card
- [ ] Desktop 1200px+ light: same, with the track spanning the card content width
- [ ] Dark theme: track ≥3:1 against the dark card and still visually below the dots
- [ ] Dots keep their 2 dp surface border (no merging into the track) and their existing colours
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (uses theme colour roles, no hardcoded colours)
