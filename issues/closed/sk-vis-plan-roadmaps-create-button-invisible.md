# Create Roadmap button has no visible container, unlike the Calendar tab's Create Study Plan

Status: claimed by codex-study at 2026-12-12T10:38:58Z
Shard: plan
Screenshots:
- build/screenshots/20261212-085033-dcb2941b/planner_roadmaps_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/planner_roadmaps_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-085033-dcb2941b/planner_roadmaps_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-085033-dcb2941b/planner_roadmaps_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-085033-dcb2941b/planner_calendar_en_375_light.png (375px phone, reference: Create Study Plan)
Source:
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (RoadmapsTab, ElevatedButton.icon ~line 47)
- lib/core/theme/app_theme.dart (elevatedButtonTheme, ~lines 164-181)
- lib/features/planner/presentation/planner_screen.dart (Calendar tab EmptyStateWidget, ~lines 402-408)

## Current
The Roadmaps tab's only create affordance is a full-width `ElevatedButton.icon`, but the app theme sets `elevation: 0` and no background colour, so it renders as M3 `surfaceContainerLow` on the page surface: fill `#f8f1fa` on `#fef7ff` = **1.05:1** in light and `#1d1b20` on `#151218` = **1.09:1** in dark (measured from the PNGs; WCAG 1.4.11 wants ≥3:1 for a component boundary). The only perceivable cue is the primary-coloured label/icon (5.84:1 light, 10.01:1 dark), so the action reads as a plain text link. On the neighbouring Calendar tab the same kind of action (`Create Study Plan`, `EmptyStateWidget` → `FilledButton.icon`) renders with the primary fill `#68548e` = **6.15:1** light / **10.88:1** dark. At 1200px the Roadmaps button also stretches the whole 840dp column (fill bbox x 180-1019.5dp, y 138-181.5dp) while the Calendar action is intrinsic width inside the empty state, so the two tabs disagree on both container and width.

## Proposed
Widget-level change in `roadmaps_tab.dart`: use `FilledButton.icon` (or `FilledButton.tonalIcon`) for `Create Roadmap` so it matches the Calendar tab's action, and consider `Align(center)` + intrinsic width on desktop instead of `width: double.infinity`. Alternative theme-level fix: give `ElevatedButton` a visible container (`backgroundColor: colorScheme.secondaryContainer`, or `elevation: 1`). Keep the existing icon (`Icons.add_road`) and l10n label.

## Acceptance
- [ ] Phone 375px: the Create Roadmap container has ≥3:1 contrast against the page background in light and dark, matching the Create Study Plan treatment
- [ ] Desktop 1200px+: same contrast, and the button no longer spans the full 840dp column (or is explicitly justified if full width is intended)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
