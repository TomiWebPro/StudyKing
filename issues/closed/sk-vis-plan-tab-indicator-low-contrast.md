# Selected tab/segment indicator is nearly indistinguishable from the surface

Status: claimed by codex at 2026-12-12T19:12:01Z
Shard: plan
Screenshots:
- build/screenshots/20261212-135556-15b9e6d2/planner_roadmaps_en_375_light.png (375px phone)
- build/screenshots/20261212-135556-15b9e6d2/planner_calendar_en_375_light.png (375px phone)
- build/screenshots/20261212-135556-15b9e6d2/planner_roadmaps_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-135556-15b9e6d2/planner_roadmaps_en_375_dark.png (375px phone, dark)
Source:
- lib/core/theme/app_theme.dart (tabBarTheme indicator/label colors, ~lines 142-152; segmentedButtonTheme, ~lines 153-175)
- lib/core/theme/app_theme.dart (light scheme, secondaryContainer #D6EAFB / onSecondaryContainer #133F62, ~lines 411-412; dark scheme, #214762 / #D2EAFF, ~lines 450-451)

## Current

The selected planner tab is drawn as a `secondaryContainer` pill on the scaffold surface, and the selected label uses `onSecondaryContainer` while unselected labels use `onSurfaceVariant`. Measured from the theme colors (and matching the PNG pixels): pill vs surface is ~1.3:1 in light mode (#D6EAFB on #F7F9F6) and ~1.8:1 in dark mode (#214762 on #101C1E); the selected vs unselected label colors differ by only ~1.4:1 in both modes. The same `secondaryContainer` token is used for the selected `SegmentedButton` fill (~lines 169-173), so the subject-mode toggle has the same weakness. All three state cues are well below the 3:1 non-text contrast guideline (WCAG 1.4.11), so users with low vision cannot reliably tell which tab or segment is active.

## Proposed

Theme-level change in `app_theme.dart` (benefits every screen that uses these controls):
- Give the selected tab a `primaryContainer` pill (or `primary.withValues(alpha: 0.12)` fill plus a 2dp `primary` underline) and set `labelColor` to `colorScheme.primary` / `onPrimaryContainer`.
- Use the same stronger token for the selected segment fill so the tab and segment states read consistently.
- Keep unselected labels on `onSurfaceVariant`.

## Acceptance

- [ ] Phone 375px: selected tab and selected segment are clearly distinguishable in en and es, light and dark (indicator fill or underline >= 3:1 against the surface)
- [ ] Desktop 1200px+: same treatment, no layout shift
- [ ] No other widget's colors regress (TabBar and SegmentedButton tests updated)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (theme tokens only, no hardcoded colors in widgets)
