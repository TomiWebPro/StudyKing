# Flows screens stretch edge-to-edge on tablet/desktop

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z (took over from codex-vis-fixes, stale)
Shard: flows
Screenshots:
- build/screenshots/20261211-073342-284d9552/lesson_list_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-073342-284d9552/lesson_list_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-073342-284d9552/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-073342-284d9552/practice_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-073342-284d9552/tutor_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-073342-284d9552/tutor_screen_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/lessons/presentation/lesson_list_screen.dart (ListView.builder, ~lines 174–201)
- lib/features/practice/presentation/screens/practice_screen.dart (_buildBody, ~lines 1242–1295; _buildFloatingActionButton `width: constraints.maxWidth - 64`, ~lines 958–1013)
- lib/features/teaching/presentation/tutor_screen.dart (body Column, ~lines 918–1006)
- lib/core/utils/responsive.dart (ResponsiveUtils only returns padding/spacing, no content max width)

## Current
All three flows screens use the full viewport at wide sizes: measured content spans ~2360 of 2400 px at 1200 (2x DPR) and ~3800 of 3840 px at 1920, i.e. only ~16 logical px padding. Lesson cards stretch to ~1856 logical px, the practice FAB becomes a ~1136px (1200) / ~1856px (1920) wide pill instead of a compact FAB, and the tutor chat/composer span the full width. This is already filed for the plan shard (mentor chat, planner form) but not for the flows screens.

## Proposed
Add a content max width to the responsive helpers and center each flows body:
- `ResponsiveUtils.contentMaxWidth` (e.g. 840 for the lesson list and tutor chat, 1000 for the practice hub).
- Wrap the scrollable content in `Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: …), child: …))`, keeping existing paddings inside the constraint so phone layout is unchanged.
- Cap the practice FAB (`SizedBox(width: min(360, constraints.maxWidth - 64))`) or use a regular FAB above the xs breakpoint.

Screen-level changes in the three screens; `responsive.dart` gets the shared constant.

## Acceptance
- [ ] Phone 375px: pixel-identical to current layout (paddings and FAB unchanged)
- [ ] Desktop 1200px+: lesson list, practice content and tutor chat are centered in a column of at most the configured max width; practice FAB is at most 360px wide
- [ ] No horizontal overflow at 768/1200/1440/1920 in en and es
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
