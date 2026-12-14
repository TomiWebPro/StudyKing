# Lesson loading skeleton stays 72dp per row while real lesson tiles grow with text scale

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-034257-3f02c61b/lessons_loading_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-034257-3f02c61b/lesson_list_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-034257-3f02c61b/lessons_loading_en_375_light.png (375px phone, 1.0x text)
- build/screenshots/20261214-034257-3f02c61b/lesson_list_en_375_light.png (375px phone, 1.0x text)
- build/screenshots/20261214-034257-3f02c61b/lesson_list_en_1200x2.0_light.png (1200px desktop, 2.0x text)
Source:
- lib/core/widgets/loading_indicator.dart (CardListSkeleton, ~lines 54-83)
- lib/features/lessons/presentation/lesson_list_screen.dart (LessonListLoading, ~lines 210-224)
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, rowHeight ~line 10, firstLineHeight ~lines 40-43, ListTile ~line 50)

## Current
The 1.0x skeleton geometry was aligned to the lesson tiles (72dp rows, `verticalSpacing` gaps), but the skeleton does not react to text scale. `LessonListLoading` passes `heights: List.filled(6, LessonListItem.rowHeight)`, i.e. six fixed 72dp shimmer rows, while the real `LessonListItem` computes `firstLineHeight` from `MediaQuery.textScalerOf(context).scale(titleStyle.fontSize!)` (~lines 41-43) and its title/subtitle wrap and grow, so `minTileHeight: 72` becomes only a floor. Measured on the 750x1600 (2x DPR) goldens: skeleton rows are 144px (72dp) with 16px (8dp) gaps at both 1.0x and 2.0x; loaded lesson tiles are 144px (72dp) at 1.0x but 302px (151dp) at 2.0x. Six skeleton rows reserve 472dp versus ~949dp for six loaded tiles, so the list roughly doubles in height the moment loading finishes.

## Proposed
Make the skeleton row height follow the same text-scale math as the tile instead of using the static constant. Widget-level change: add a shared `LessonListItem.estimatedHeight(BuildContext)` (or scale `rowHeight` with `MediaQuery.textScalerOf(context)` clamped to a sane max) and have `LessonListLoading` pass that per-row height; optionally let `CardListSkeleton` scale its `heights` when a `textScaleAware` flag is set. Keep the shimmer gradient, the semantics label, the 1.0x geometry (72dp rows, 8dp gaps) and the existing list padding unchanged.

## Acceptance
- [ ] Phone 375px at 2.0x: skeleton row height matches loaded tile height within ±4dp (no visible list jump when loading finishes)
- [ ] Desktop 1200px+ at 2.0x: same match, using the shared height formula rather than a per-breakpoint constant
- [ ] 1.0x goldens unchanged: 72dp rows with `verticalSpacing` gaps
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
