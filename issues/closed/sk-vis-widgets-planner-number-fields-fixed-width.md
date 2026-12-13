# Planner Days/Hours fields are locked to 240dp and left-aligned on desktop

Status: claimed by codex-dec13 at 2026-12-13T00:16:50Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-205653-e33ccc09/planner_screen_en_1440_light.png (1440px desktop)

Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (desktop `Row` with `SizedBox(width: 240, child: field)` for each numeric field, ~line 524)

## Current

At 1440 the "Days" and "Hours/Day" fields render 240dp each at the left of the 840dp form column, leaving roughly 340dp of dead space to their right. Siblings on the same form are full-width (course field, plan-name field) or ~420dp (segmented control), so one form mixes three width rules. At 375 (`narrow`) the same fields are full width in a column, which looks correct.

## Proposed

On non-xs widths, let the pair share the row: wrap each field in `Expanded` (keeping `horizontalSpacing`), or give the pair one responsive token (e.g. half the form width each). Keep the xs column full-width exactly as today. Do not change validation or labels.

Scope: widget-level (`study_plan_tab.dart` only).

## Acceptance

- [ ] Phone 375px: unchanged - fields stay stacked and full width
- [ ] Desktop 1200px+: the two fields split the form width evenly with no dead space, aligning with the full-width fields above/below
- [ ] At 2x text scale the fields do not overflow and error text stays readable
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
