# Subject progress bar paints low progress as an error state

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-044909-3192fc78/planner_populated_summary_en_375_light.png (375px phone)
- build/screenshots/20261214-044909-3192fc78/planner_populated_summary_es_375_light.png (375px phone, es)
- build/screenshots/20261214-044909-3192fc78/planner_populated_summary_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/syllabus_progress_card.dart (SyllabusProgressCard, ~lines 156-172 and ~228-232)

## Current
In the syllabus progress card the percentage label (e.g. "33 %") is drawn in `colorScheme.primary`, but the progress bar right above it uses `_getProgressColor`, which returns `colorScheme.error` for any value below 0.5. With the golden fixture's 1/3 mastered topics the card therefore shows a red "failure" bar next to a green 33 % label: two indicators of the same value disagree in color, and ordinary low progress is signalled as an error (nothing failed). The open-state colored bar also uses `tertiary` between 50 and 80 %, so the bar changes hue purely as a function of progress, independent of the label.

## Proposed
Widget-level change in `SyllabusProgressCard._buildContent` / `_getProgressColor`. Note: this is the same class of defect as the closed `sk-vis-widgets-semantic-status-colors-inconsistent` (ordinary progress painted as error), but that fix did not cover this planner widget - it is still reproducible in the current run's goldens, so treat it as an uncovered instance rather than a duplicate.
- Use one semantic color for progress. Simplest: keep the bar and the percent label both `colorScheme.primary` (progress is neutral information, not an error).
- If a tiered cue is wanted, use `tertiary` for in-progress (< 50 %) and `primary` for >= 50 %, and use the same color for the percent text so the two never disagree.
- Reserve `colorScheme.error` for actual failure states (e.g. when progress data fails to load).
Do not change the bar height/radius or the surrounding layout; this is a color-role fix only.

## Acceptance
- [ ] Phone 375px: at 33 % mastery the bar and the "33 %" label use the same non-error color family (no red bar).
- [ ] Desktop 1200px+: same rendering in the summary tab.
- [ ] es locale: same colors with the comma-decimal percent label.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
