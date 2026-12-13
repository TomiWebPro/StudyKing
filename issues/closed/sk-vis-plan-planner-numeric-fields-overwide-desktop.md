# Days and Hours/Day inputs stretch to ~410 dp each on desktop for one- or two-digit values

Status: claimed by codex at 2026-12-12T19:15:46Z
Shard: plan
Screenshots:
- build/screenshots/20261212-120003-9845d55b/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-120003-9845d55b/planner_screen_en_1440_light.png (1440px desktop)
- build/screenshots/20261212-120003-9845d55b/planner_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261212-120003-9845d55b/planner_screen_es_1200_dark.png (1200px desktop, es, dark)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (LayoutBuilder + Row with `Expanded(child: field)` for Days and Hours/Day, ~lines 468-513)
- lib/core/utils/responsive.dart (formMaxWidth 840, horizontalSpacing 20 at lg, lines 39 and 152-164)

## Current

At md/lg widths the form content is correctly capped at 840 dp, but the Days and Hours/Day fields split that width into two boxes of ~410 dp each (measured on the 1200 golden: outlines at image x 360-1179 and 1220-2039, i.e. 819 px = 409.5 dp per field at 2x). Both inputs hold at most two digits, and their helper lines are short ("Number of study days", "Hours each day (1-24)"), so most of each box is empty; the pair visually dominates the form and pushes the primary Generate button far down the page. The same layout applies at 768 (two ~362 dp boxes).

## Proposed

Keep the responsive row (fields still stack below 600px), but cap the numeric fields instead of letting them consume half the form each:

- Replace the two `Expanded` children with fixed-constrained ones, e.g. `ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: field)`, and keep the Row left-aligned with `ResponsiveUtils.horizontalSpacing(context)` between them.
- A `240 dp` cap keeps each helper text on one line in both locales and leaves the rest of the row as intentional whitespace instead of two oversized inputs.
- Widget-level change in `study_plan_tab.dart` only; no change to the dropdown, plan-name field, or button.

## Acceptance

- [ ] Phone 375px: Days and Hours/Day keep their current full-width stacked layout (unchanged)
- [ ] Desktop 1200px+: each numeric field is at most 240 dp wide, both share the same height and baseline, helper text is not truncated in en or es, and no overflow appears in light or dark mode
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
