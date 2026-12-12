# Lesson list loading skeleton ignores the centered content column

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: flows
Screenshots:
- build/screenshots/20261212-034452-c1471561/lessons_loading_en_1200_light.png (1200px desktop, skeleton state)
- build/screenshots/20261212-034452-c1471561/lesson_list_en_1200_light.png (1200px desktop, loaded list)
- build/screenshots/20261212-034452-c1471561/lessons_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-034452-c1471561/lessons_empty_en_1200_light.png (1200px desktop, empty state for comparison)
Source:
- lib/features/lessons/presentation/lesson_list_screen.dart (LessonListScreen build, loading branch ~lines 117–121)
- lib/core/widgets/loading_indicator.dart (CardListSkeleton, ~lines 51–73)
- Related same pattern: lib/features/lessons/presentation/lesson_detail_screen.dart (~line 266)

## Current
On desktop the loaded lesson list is centered in a 1024px column (measured in the golden: content spans x=88–1112 logical at 1200px, i.e. `centeredPadding(listPadding, flowMaxWidth)`), and the empty/error states are centered at ≤520px. The loading state instead uses `SingleChildScrollView(padding: ResponsiveUtils.screenPadding(context), child: CardListSkeleton())`, and `CardListSkeleton` renders `ShimmerWidget(width: double.infinity, height: 88)` bars, so at 1200px the skeleton spans 1136 logical px starting at x=32 while the loaded list starts at x=88. In the golden the skeleton fixture is similarly full-bleed: measured non-background content spans 1176 of 1200 logical px (x=12–1188) versus the loaded list's 1024px centered column. The placeholder therefore "jumps" narrower and right when loading finishes, and it is the only lesson-list state that ignores the content column.

## Proposed
Make the loading branch use the same content grid as the loaded list (screen-level change in `lesson_list_screen.dart`; no change to the skeleton widget itself):
- Replace `ResponsiveUtils.screenPadding(context)` with `ResponsiveUtils.centeredPadding(context, ResponsiveUtils.listPadding(context), ResponsiveUtils.flowMaxWidth)` in the loading `SingleChildScrollView`, matching the `ListView.builder` padding below.
- Optionally cap the skeleton cards at `flowMaxWidth` inside `CardListSkeleton` via an optional `maxWidth`/`constraints` parameter (widget-level), so any screen embedding it inherits the centered column.
- Apply the same padding to the loading branch of `lesson_detail_screen.dart` for consistency.
Below 1024px the constraint is a no-op, so phone/tablet layouts stay pixel-identical.

## Acceptance
- [ ] Phone 375px: loading skeleton unchanged (12dp side padding, six 88dp shimmer cards)
- [ ] Desktop 1200px+: skeleton bars are centered in the same 1024px column as the loaded lesson list (left edge 88px, right edge 1112px), not full-bleed
- [ ] Loading → loaded transition does not shift the left edge of the content column on desktop
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
