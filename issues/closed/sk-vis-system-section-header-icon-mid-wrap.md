# Section header icon centres across a wrapped title instead of aligning to its first line

Status: claimed by codex at 2026-12-12T19:32:39Z
Shard: system
Screenshots:
- build/screenshots/20261212-194700-1f1b4e98/dashboard_empty_en_375x2.0_light.png (375px phone, 2x text scale)
- build/screenshots/20261212-194700-1f1b4e98/dashboard_empty_en_375x2.0_dark.png (375px phone, 2x text scale)
- build/screenshots/20261212-194700-1f1b4e98/dashboard_empty_es_375x2.0_light.png (375px phone, 2x text scale, es)
- build/screenshots/20261212-194700-1f1b4e98/dashboard_empty_en_375_light.png (375px phone, 1x reference)
Source:
- lib/core/widgets/section_header.dart (SectionHeader, Row ~line 20, Icon ~lines 23-27, Expanded/Text ~lines 28-33)
- lib/features/dashboard/presentation/widgets/lessons_needing_review_card.dart (SectionHeader usage ~line 45)
- lib/core/utils/responsive.dart (ResponsiveUtils.iconSize ~line 62)

## Current
At 2x text scale on a 375px phone, `lessonsNeedingReviewTitle` ("Lessons needing review" / "Lecciones por repasar") wraps to two lines. `SectionHeader` builds a `Row` with the default `crossAxisAlignment: center`, so the flag icon (20dp base, scaled by `ResponsiveUtils.iconSize` and clamped to 1.5x = 30dp) is centred against the whole two-line text block. In the PNG the icon sits on the boundary between line 1 and line 2 rather than beside the first line; at 1x the title is one line and the header looks correct. This is structural in the shared widget: every `SectionHeader` user (dashboard cards, planner, practice, mentor) inherits the same behaviour whenever a title wraps.

## Proposed
Widget-level fix in `SectionHeader`: set `crossAxisAlignment: CrossAxisAlignment.start` on the `Row`, and add a small top padding to the icon if optical alignment to the first line's cap height is wanted (e.g. `(firstLineHeight - iconSize) / 2`, computed from `theme.textTheme.titleMedium`). Keep the trailing widget aligned with the first line as well (or wrap it in an `Align` if it should stay centred). No screen changes needed; all call sites inherit the corrected alignment.

## Acceptance
- [ ] Phone 375px at 2x text scale: the leading icon's vertical centre lies within the first text line's cap-height band (±2dp) in `dashboard_empty` en and es, light and dark
- [ ] Desktop 1200px+ at 1x: no visual change; icon and single-line title remain vertically centred as today
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (hand-written fakes, Riverpod overrides, i18n rules)
