# Section headers use three type scales and four icon sizes

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-082706-0982fdc9/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-082706-0982fdc9/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-082706-0982fdc9/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-082706-0982fdc9/daily_activity_heatmap_en_375_light.png (375px phone)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow header, ~lines 31-37)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_buildHeader, ~lines 188-195)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart ("Getting started", ~lines 136-141)
- lib/features/mentor/presentation/mentor_screen.dart (_reportSectionHeader, ~lines 1552-1564)
- lib/features/mentor/presentation/mentor_screen.dart (welcome header, ~lines 945-972)
- lib/features/planner/presentation/widgets/daily_plans_section.dart ("your study schedule", ~lines 35-36)
- lib/features/planner/presentation/widgets/scheduled_lessons_section.dart (scheduled-lessons header, ~lines 28-32)
- lib/features/practice/presentation/screens/practice_screen.dart ("Your subjects", ~lines 1364-1365)

## Current
The same role ("icon + section title" at heading level 3) renders with three different text styles and four icon sizes: `SummaryRow` and `DailyActivityHeatmap` use `titleMedium` with 20px/default-24px icons, "Getting started" uses `titleLarge` bold with a 28px icon, the mentor report header uses `titleSmall` w600 with a 20px icon, and in the planner "your study schedule" is `titleLarge` while the scheduled-lessons header directly below it is `titleMedium` with an 18px icon. OCR of the 375px dashboard/practice/mentor goldens shows header word heights ranging from ~27px to ~46px (@2x) on the same screen width, i.e. the headers visibly change size from section to section.

## Proposed
Widget-level: add one shared `SectionHeader` in `lib/core/widgets/` (icon 20, `titleMedium`, optional trailing action, `Semantics(headingLevel: 3)`, 8px icon-text gap) and migrate the call sites above to it. Reserve `titleLarge` for screen-level hero headings (empty-state titles) and document that exception. Do not restyle the surrounding cards.

## Acceptance
- [ ] Phone 375px: every section header on dashboard, practice, planner and mentor has the same text size and a 20px leading icon
- [ ] Desktop 1200px+: same header metrics, no wrapping or clipping of longer `es` strings
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
