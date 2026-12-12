# Section headings bypass the shared SectionHeader with different gaps, weights and icon sizes

Status: claimed by codex-study at 2026-12-12T10:38:21Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-095340-7df992a5/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-095340-7df992a5/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-095340-7df992a5/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/section_header.dart (SectionHeader, ~20-37: 8dp gap, responsive icon size, titleMedium, headingLevel 3)
- lib/features/dashboard/presentation/widgets/next_up_card.dart (heading Row, ~77-86)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (heading Row, ~135-161)
- lib/features/practice/presentation/screens/practice_screen.dart ("Recent Sessions" label, ~1230-1238)

## Current

`SectionHeader` exists and is used by 10+ widgets (summary row, mentor, planner, sessions, subject stats...), but several section headings bypass it and drift:

- Dashboard "Next Up" hand-builds a Row with a fixed `AppIconSize.inline` icon (not the responsive `ResponsiveUtils.iconSize`) and adds `fontWeight: AppWeight.title` on top of `titleMedium`.
- Dashboard "Getting Started" uses a 12dp icon gap instead of 8dp, a fixed icon size, and no heading semantics (the shared header sets `headingLevel: 3`).
- Practice "Recent Sessions" is a bare `labelMedium` line with no icon - a third tier for the same job.

So section headings on the same screen render at different sizes, weights, gaps and semantics depending on which file built them, and none of the hand-rolled ones scale their icon at lg.

## Proposed

Widget-level: replace the hand-rolled heading rows with `SectionHeader(...)`, using its `trailing` slot for extras such as the "Getting Started" progress pill. For "Recent Sessions", either promote it to `SectionHeader` or deliberately demote it to a documented label style (and keep that choice consistent across screens). Do not change card content, copy or colors. Add a small widget test asserting the dashboard and practice headings use the shared header.

## Acceptance
- [ ] Phone 375px: "Next Up", "Getting Started" and "Recent Sessions" share one documented heading anatomy (8dp gap, responsive icon size, titleMedium, heading semantics) or a documented lower tier
- [ ] Desktop 1200px+: same anatomy; icons follow the responsive token at the lg breakpoint
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
